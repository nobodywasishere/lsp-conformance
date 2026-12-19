require "./check"

module EditorResults
  FEATURES = %w[documentSymbol workspaceSymbol prepareCallHierarchy prepareTypeHierarchy
    signatureHelp documentHighlight selectionRange foldingRange prepareRename inlayHint
    diagnostic semanticTokens semanticTokensRange semanticTokensDelta
    incomingCalls outgoingCalls supertypes subtypes]

  def self.judge(check : Check, result : JSON::Any, doc : Document?, caps : JSON::Any?) : String
    case check.feature
    when "documentSymbol"
      check.match_set(symbol_names(result), check.names)
    when "workspaceSymbol", "prepareCallHierarchy", "prepareTypeHierarchy",
         "incomingCalls", "outgoingCalls", "supertypes", "subtypes"
      hierarchy(check, result)
    when "signatureHelp"
      signature(check, result)
    when "diagnostic"
      diagnostics(check, result)
    when "semanticTokens", "semanticTokensDelta", "semanticTokensRange"
      tokens(check, result, caps)
    when "inlayHint"
      hints(check, result)
    else
      ranges(check, result, doc || raise "Missing current document")
    end
  end

  private def self.hierarchy(check, result)
    names = result.as_a.map do |entry|
      item = case check.feature
             when "incomingCalls" then entry["from"]
             when "outgoingCalls" then entry["to"]
             else                      entry
             end
      item["name"].as_s
    end

    status(names.empty?, names.includes?(check.expected))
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

    index = result["activeSignature"]?.try(&.as_i) || 0
    active = signatures[index.in?(0...signatures.size) ? index : 0]

    if check.operator == "includes"
      return active["label"].as_s.includes?(check.expected) ? "pass" : "wrong"
    end

    active_parameter(check, active, result)
  end

  private def self.active_parameter(check, active, result)
    parameter = active["activeParameter"]? || result["activeParameter"]?
    count = active["parameters"]?.try(&.as_a.size) || 0
    number = parameter ? parameter.as_i? : 0
    status(number.nil? || count.zero?, number == check.expected.to_i && check.expected.to_i < count)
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
    when "documentHighlight"
      actual = result.as_a.map { |entry| span(entry["range"]).to_s }
      wanted = check.location_check? ? check.names.map { |name| target(doc, name).to_s } : [] of String
      check.match_set(actual, wanted)
    when "prepareRename"
      if check.operator == "empty"
        return "wrong"
      end

      span(result["range"]? || result) == target(doc, check.expected) ? "pass" : "wrong"
    when "selectionRange"
      selection(check, result, doc)
    else
      folding(check, result, doc)
    end
  end

  private def self.folding(check, result, doc)
    line = doc.labels[check.expected].line
    last = line + doc.offset
    # Some editors leave the closing delimiter visible.
    ends = [last]

    if doc.text.lines[line].strip == "end" && last > check.line + 1
      ends << last - 1
    end

    matched = result.as_a.any? { |fold| fold["startLine"] == check.line && ends.includes?(fold["endLine"].as_i) }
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
    labels = result.as_a.compact_map do |hint|
      if point(hint["position"]) == {check.line, check.character}
        label = hint["label"]
        label.as_s? || label.as_a.join(&.["value"].as_s)
      end
    end

    status(labels.empty?, labels.any?(&.includes?(check.expected)))
  end

  private def self.diagnostics(check, result)
    unless result["kind"] == "full"
      return "wrong"
    end

    items = result["items"].as_a

    if check.operator == "empty"
      return items.empty? ? "pass" : "wrong"
    end

    severity = %w[error warning information hint].index!(check.expected) + 1
    matched = items.any? do |item|
      item["range"]["start"]["line"] == check.line && item["severity"]? == severity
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
      line += delta
      column = delta.zero? ? column + start : start
      kind = legend[index].as_s
      found ||= line == check.line && check.character.in?(column...(column + length)) && kind == check.expected
    end

    status(data.empty?, found)
  end
end
