require "./check"

# LSP 3.18: most textDocument methods use a position and a provider
# named after the method. Keep the exceptions in one place.
module Protocol
  TOKEN_TYPES = %w[namespace type class enum interface struct typeParameter parameter
    variable property enumMember event function method macro keyword modifier comment
    string number regexp operator decorator]

  def self.supported?(caps : JSON::Any, feature : String) : Bool
    case feature
    when "prepareRename"
      caps["renameProvider"]?.try(&.as_h?).try(&.["prepareProvider"]?) == true
    when "semanticTokens"
      provider = caps["semanticTokensProvider"]?.try(&.as_h?)
      !!(provider && provider["full"]?.try(&.raw) && provider["legend"]?)
    else
      provider = case feature
                 when "prepareCallHierarchy" then "callHierarchy"
                 when "prepareTypeHierarchy" then "typeHierarchy"
                 else                             feature
                 end
      !!caps["#{provider}Provider"]?.try(&.raw)
    end
  end

  def self.method(feature : String) : String
    case feature
    when "workspaceSymbol" then "workspace/symbol"
    when "semanticTokens"  then "textDocument/semanticTokens/full"
    else                        "textDocument/#{feature}"
    end
  end

  def self.params(uri : String, check : Check) : NamedTuple
    document = {uri: uri}
    point = {line: check.line, character: check.character}
    params = {textDocument: document, position: point}

    case check.feature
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
    when "inlayHint"
      range = {start: {line: check.line, character: 0}, end: {line: check.line + 1, character: 0}}
      {textDocument: document, range: range}
    else
      params
    end
  end
end
