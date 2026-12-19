require "./check"

# LSP 3.18: most textDocument methods use a position and a provider
# named after the method. Keep the exceptions in one place.
module Protocol
  HIERARCHIES = {
    "incomingCalls" => "callHierarchy",
    "outgoingCalls" => "callHierarchy",
    "supertypes"    => "typeHierarchy",
    "subtypes"      => "typeHierarchy",
  }

  TOKEN_TYPES = %w[namespace type class enum interface struct typeParameter parameter
    variable property enumMember event function method macro keyword modifier comment
    string number regexp operator decorator]

  def self.supported?(caps : JSON::Any, feature : String) : Bool
    case feature
    when "codeAction"
      quick_fixes?(caps["codeActionProvider"]?)
    when "formatting"
      !!caps["documentFormattingProvider"]?.try(&.raw)
    when "rangeFormatting"
      !!caps["documentRangeFormattingProvider"]?.try(&.raw)
    when "rangesFormatting"
      caps["documentRangeFormattingProvider"]?.try(&.as_h?).try(&.["rangesSupport"]?) == true
    when "publishDiagnostics"
      sync = caps["textDocumentSync"]?
      sync.try(&.as_h?).try(&.["openClose"]?) == true || !!sync.try(&.as_i?).try(&.in?(1, 2))
    when "prepareRename"
      caps["renameProvider"]?.try(&.as_h?).try(&.["prepareProvider"]?) == true
    when "semanticTokens", "semanticTokensDelta", "semanticTokensRange"
      tokens_supported?(caps, feature)
    else
      provider = case feature
                 when "prepareCallHierarchy" then "callHierarchy"
                 when "prepareTypeHierarchy" then "typeHierarchy"
                 else                             HIERARCHIES.fetch(feature, feature)
                 end
      !!caps["#{provider}Provider"]?.try(&.raw)
    end
  end

  private def self.quick_fixes?(actions)
    kinds = actions.try(&.as_h?).try(&.["codeActionKinds"]?).try(&.as_a?)
    unless kinds
      return !!actions.try(&.raw)
    end

    kinds.any? { |kind| kind == "" || kind == "quickfix" || kind.as_s.starts_with?("quickfix.") }
  end

  private def self.tokens_supported?(caps, feature)
    provider = caps["semanticTokensProvider"]?.try(&.as_h?)
    unless provider && provider["legend"]?
      return false
    end

    case feature
    when "semanticTokensDelta"
      provider["full"]?.try(&.as_h?).try(&.["delta"]?) == true
    when "semanticTokensRange"
      !!provider["range"]?.try(&.raw)
    else
      !!provider["full"]?.try(&.raw)
    end
  end

  def self.method(feature : String) : String
    if group = HIERARCHIES[feature]?
      return "#{group}/#{feature}"
    end

    case feature
    when "workspaceSymbol"     then "workspace/symbol"
    when "semanticTokens"      then "textDocument/semanticTokens/full"
    when "semanticTokensRange" then "textDocument/semanticTokens/range"
    when "semanticTokensDelta" then "textDocument/semanticTokens/full/delta"
    else                            "textDocument/#{feature}"
    end
  end

  def self.params(uri : String, check : Check) : NamedTuple
    document = {uri: uri}
    point = {line: check.line, character: check.character}
    params = {textDocument: document, position: point}

    case check.feature
    when "formatting", "rangeFormatting", "rangesFormatting"
      formatting_params(document, check)
    when "references"
      params.merge(context: {includeDeclaration: true})
    when "rename"
      params.merge(newName: check.replacement)
    when "workspaceSymbol"
      {query: check.expected}
    when "documentSymbol", "foldingRange", "semanticTokens", "diagnostic"
      {textDocument: document}
    when "selectionRange"
      {textDocument: document, positions: [point]}
    when "inlayHint", "semanticTokensRange"
      range = {start: {line: check.line, character: 0}, end: {line: check.line + 1, character: 0}}
      {textDocument: document, range: range}
    else
      params
    end
  end

  private def self.formatting_params(document, check)
    options = {tabSize: 2, insertSpaces: true}
    params = {textDocument: document, options: options}
    range = {start: {line: check.line, character: 0}, end: {line: check.line + 1, character: 0}}
    case check.feature
    when "rangeFormatting"  then params.merge(range: range)
    when "rangesFormatting" then params.merge(ranges: [range])
    else                         params
    end
  end

  def self.request(client : Client, uri : String, check : Check, limit : Time::Span) : JSON::Any
    feature = check.feature
    params = params(uri, check)
    deadline = Time.instant + limit

    if group = HIERARCHIES[feature]?
      prepare = group == "callHierarchy" ? "prepareCallHierarchy" : "prepareTypeHierarchy"
      items = client.request(method(prepare), params, limit)
      unless items.as_a?
        return JSON::Any.new(nil)
      end

      combined = [] of JSON::Any
      items.as_a.each do |item|
        response = client.request(method(feature), {item: item}, remaining(deadline))

        if entries = response.as_a?
          combined.concat(entries)
        end
      end

      JSON::Any.new(combined)
    elsif feature == "semanticTokensDelta"
      full = client.request(method("semanticTokens"), {textDocument: {uri: uri}}, limit)
      id = full.as_h?.try(&.["resultId"]?)
      unless id
        return JSON::Any.new(nil)
      end

      delta = client.request(method(feature), {textDocument: {uri: uri}, previousResultId: id}, remaining(deadline))
      apply_delta(full, delta)
    else
      client.request(method(feature), params, limit)
    end
  end

  private def self.remaining(deadline)
    limit = deadline - Time.instant
    if limit <= Time::Span.zero
      raise Client::RequestTimeout.new("No time left for follow-up")
    end

    limit
  end

  # Delta edit offsets all refer to the previous integer array.
  def self.apply_delta(full : JSON::Any, delta : JSON::Any) : JSON::Any
    edits = delta.as_h?.try(&.["edits"]?)
    unless edits
      return delta
    end

    data = full["data"].as_a.dup
    boundary = data.size
    edits.as_a.sort_by(&.["start"].as_i).reverse_each do |edit|
      start = edit["start"].as_i
      count = edit["deleteCount"].as_i
      unless start >= 0 && count >= 0 && start + count <= boundary
        raise Client::ResponseError.new("Invalid semantic token delta")
      end

      data[start, count] = edit["data"]?.try(&.as_a) || [] of JSON::Any
      boundary = start
    end

    JSON::Any.new({"data" => JSON::Any.new(data)})
  rescue KeyError | TypeCastError | OverflowError
    raise Client::ResponseError.new("Invalid semantic token delta")
  end
end
