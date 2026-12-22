require "./check"

module EditorResults
  FEATURES = %w[documentSymbol workspaceSymbol prepareCallHierarchy prepareTypeHierarchy
    signatureHelp documentHighlight selectionRange foldingRange prepareRename inlayHint
    diagnostic publishDiagnostics workspaceDiagnostic semanticTokens semanticTokensRange semanticTokensDelta
    incomingCalls outgoingCalls supertypes subtypes linkedEditingRange]

  DIAGNOSTICS = %w[diagnostic publishDiagnostics workspaceDiagnostic]

  def self.judge(check : Check, result : JSON::Any, doc : Document?, caps : JSON::Any?) : String
    case check.feature
    when "documentSymbol"
      names = symbol_names(result).map { |name| display_name(name) }
      check.match_set(names, check.names)
    when "workspaceSymbol", "prepareCallHierarchy", "prepareTypeHierarchy",
         "incomingCalls", "outgoingCalls", "supertypes", "subtypes"
      hierarchy(check, result, doc)
    when "signatureHelp"
      signature(check, result)
    when .in?(DIAGNOSTICS)
      diagnostics(check, result)
    when "semanticTokens", "semanticTokensDelta", "semanticTokensRange"
      tokens(check, result, caps)
    when "inlayHint"
      hints(check, result)
    else
      ranges(check, result, doc || raise "Missing current document")
    end
  end

  private def self.hierarchy(check, result, doc)
    items = result.as_a.map do |entry|
      case check.feature
      when "incomingCalls" then entry["from"]
      when "outgoingCalls" then entry["to"]
      else                      entry
      end
    end

    matches = items.select { |item| display_name(item["name"].as_s) == check.expected }
    status(items.empty?, matches.any? { |item| selects_name?(item, doc) })
  end

  # Selecting an item reveals its selection range. LSP suggests the name,
  # but the start of its declaration leads the reader there too.
  private def self.selects_name?(item, doc)
    range = item["selectionRange"]?
    unless range && doc && item["uri"]? == doc.uri
      return true
    end

    line, column = point(range["start"])
    units = (doc.current_text.lines[line]? || "").to_utf16
    text = String.from_utf16(units[column..]? || units[0, 0])
    name = item["name"].as_s[/[^#.:]+\z/]? || ""
    text.matches?(/(?<![\w@])#{Regex.escape(display_name(name))}/)
  end

  # Some outlines and hierarchy items include a method's parameters.
  # Keep any owner qualification and instance/class separator intact.
  def self.display_name(name : String) : String
    name.sub(/\A([\p{L}_][\p{L}\p{N}_]*[?!]?)\(.*\)\z/, "\\1")
  end

  def self.completion_name(label : String) : String
    name = label.strip.lchop("::")
    name.sub(/\A([\p{L}_][\p{L}\p{N}_]*[?!]?)(?:\(.*\))?(?:\s*:(?!:)\s*\S.*)?\z/, "\\1")
  end

  private def self.status(empty, matched)
    if empty
      return "missing"
    end

    matched ? "pass" : "wrong"
  end

  private def self.symbol_names(result) : Array(String)
    result.as_a.flat_map do |symbol|
      names = [symbol["name"].as_s]

      if children = symbol["children"]?
        names.concat(symbol_names(children))
      end

      names
    end
  end

  private def self.signature(check, result)
    signatures = result["signatures"].as_a

    if check.operator == "empty"
      return signatures.empty? ? "pass" : "wrong"
    end

    if signatures.empty?
      return "missing"
    end

    index = result["activeSignature"]?.try(&.as_i?) || 0
    active = signatures[index.in?(0...signatures.size) ? index : 0]

    if check.operator == "includes"
      return active["label"].as_s.matches?(/(?<![\w@])#{Regex.escape(check.expected)}(?!\w)/) ? "pass" : "wrong"
    end

    active_parameter(check, active, result)
  end

  # The index refers to the server's own parameter list, which may omit
  # or reorder parameters. Compare the parameter it selects by name.
  private def self.active_parameter(check, active, result)
    parameters = active["parameters"]?.try(&.as_a?)
    number = (active["activeParameter"]? || result["activeParameter"]? || JSON::Any.new(0_i64)).as_i?

    if parameters.nil? || parameters.empty? || number.nil?
      return "missing"
    end

    # LSP selects the first parameter when the index is out of range.
    index = number.in?(0...parameters.size) ? number : 0
    if wanted = check.expected.to_i?
      return index == wanted ? "pass" : "wrong"
    end

    label = parameter_label(active["label"].as_s, parameters[index]["label"])
    parameter_names(label).includes?(check.expected) ? "pass" : "wrong"
  end

  # A label is either text or UTF-16 offsets into the signature.
  private def self.parameter_label(signature, label)
    if text = label.as_s?
      return text
    end

    start, finish = label.as_a.map(&.as_i)
    String.from_utf16(signature.to_utf16[start...finish])
  end

  # Both the external and the internal name identify a parameter. Names
  # in its restriction or default value do not.
  private def self.parameter_names(label)
    declaration = label.partition(/\s*:|\s*=/).first
    declaration.scan(/[\p{L}_][\p{L}\p{N}_]*/).map(&.[0])
  end

  private def self.point(json)
    {json["line"].as_i, json["character"].as_i}
  end

  private def self.span(range)
    {point(range["start"]), point(range["end"])}
  end

  private def self.target(doc, name)
    label = doc.labels[name]
    line = label.line + doc.offset
    { {line, label.column}, {line, label.column + label.width} }
  end

  private def self.ranges(check, result, doc)
    case check.feature
    when "linkedEditingRange"
      actual = result["ranges"].as_a.map { |range| span(range) }
      wanted = check.names.map { |name| target(doc, name) }
      status(actual.empty?, actual.sort! == wanted.sort!)
    when "documentHighlight"
      actual = result.as_a.map { |entry| span(entry["range"]).to_s }
      wanted = check.location_check? ? check.names.map { |name| target(doc, name).to_s } : [] of String
      check.match_set(actual, wanted)
    when "prepareRename"
      if check.operator == "empty"
        return "wrong"
      end

      expected = target(doc, check.expected)
      if result["defaultBehavior"]? == true && !result["range"]?
        return default_identifier(doc, check) == expected ? "pass" : "wrong"
      end

      span(result["range"]? || result) == expected ? "pass" : "wrong"
    when "selectionRange"
      selection(check, result, doc)
    else
      folding(check, result, doc)
    end
  end

  private def self.default_identifier(doc, check)
    line = doc.current_text.lines[check.line]
    line.scan(/[\p{L}_][\p{L}\p{N}_]*/) do |match|
      start = line[0...match.begin].to_utf16.size
      finish = start + match[0].to_utf16.size
      if check.character.in?(start...finish)
        return { {check.line, start}, {check.line, finish} }
      end
    end

    nil
  end

  private def self.folding(check, result, doc)
    line = doc.labels[check.expected].line
    last = line + doc.offset
    # Some editors leave the closing delimiter visible.
    ends = [last]

    if doc.text.lines[line].strip == "end" && last > check.line + 1
      ends << last - 1
    end

    # The editor offers one fold per line, so a second end is a conflict.
    folds = result.as_a.select(&.["startLine"].==(check.line))
    matched = !folds.empty? && folds.all? { |fold| ends.includes?(fold["endLine"].as_i) }
    status(result.as_a.empty?, matched)
  end

  private def self.selection(check, result, doc)
    if result.as_a.size != 1
      return result.as_a.empty? ? "missing" : "wrong"
    end

    node = result[0]
    expected = target(doc, check.expected)
    left = right = {check.line, check.character}
    found = false

    loop do
      start, finish = span(node["range"])
      unless start <= left && finish >= right
        return "wrong"
      end

      found ||= {start, finish} == expected
      left, right = start, finish
      node = node["parent"]? || break
    end

    found ? "pass" : "wrong"
  end

  private def self.hints(check, result)
    here = result.as_a.select { |hint| point(hint["position"]) == {check.line, check.character} }

    # A type and a parameter name can share a position. More hints than
    # that would bury the right one.
    if here.size > 2
      return "wrong"
    end

    statuses = here.map { |hint| hint_status(hint, check) }
    %w[pass partial wrong].find { |status| statuses.includes?(status) } || "missing"
  end

  def self.hint_status(hint : JSON::Any, check : Check) : String
    text = hint_text(hint["label"]).strip(" :")
    if check.operator == "parameter"
      return text == check.expected ? "pass" : "wrong"
    end

    actual = TypeName.parse(text)
    wanted = TypeName.parse(check.expected)
    unless actual && wanted
      return "wrong"
    end

    actual == wanted ? "pass" : (actual.outline_of?(wanted) ? "partial" : "wrong")
  end

  def self.hint_text(label : JSON::Any) : String
    label.as_s? || label.as_a.join(&.["value"].as_s)
  end

  private def self.diagnostics(check, result)
    if check.feature.in?("workspaceDiagnostic", "diagnostic") && result["kind"] == "unobserved"
      return "unobserved"
    end

    unless result["kind"] == "full"
      return "wrong"
    end

    items = result["items"].as_a

    if check.operator == "empty"
      return items.empty? ? "pass" : "wrong"
    end

    if check.operator == "noErrors"
      return no_errors(items)
    end

    diagnostic_severity(check, items)
  end

  private def self.no_errors(items)
    if items.any? { |item| item["severity"]? == 1 }
      return "wrong"
    end

    items.all? { |item| item["severity"]?.try(&.as_i?).try(&.in?(2, 3, 4)) } ? "pass" : "unobserved"
  end

  private def self.diagnostic_severity(check, items)
    expected = check.assertion == "diagnostic.related" ? check.item_expectation : check.expected
    severity = %w[error warning information hint].index!(expected) + 1
    candidates = items.select { |item| item["range"]["start"]["line"] == check.line }
    matched = candidates.any? { |item| item["severity"]? == severity }
    if !matched && check.feature.in?("workspaceDiagnostic", "diagnostic") && candidates.any? { |item| !item["severity"]? }
      return "unobserved"
    end

    status(items.empty?, matched)
  end

  private def self.tokens(check, result, caps)
    legend = (caps || raise "Missing capabilities")["semanticTokensProvider"]["legend"]["tokenTypes"].as_a
    data = result["data"].as_a
    line = column = 0
    found = false

    data.each_slice(5) do |entry|
      unless entry.size == 5 && entry.all? { |value| value.as_i >= 0 }
        return "wrong"
      end

      delta, start, length, index, _ = entry.map(&.as_i)
      if length.zero?
        return "wrong"
      end

      line += delta
      column = delta.zero? ? column + start : start
      kind = legend[index].as_s
      found ||= line == check.line && check.character.in?(column...(column + length)) && kind == check.expected
    end

    status(data.empty?, found)
  end
end
