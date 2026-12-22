require "json"

# Follows every rule by default. Each fault breaks the one it names.
module ComplianceServer
  @@fault = ""
  @@state = "new"
  @@text = ""

  def self.receive(message : JSON::Any, fault : String, & : NamedTuple(id: JSON::Any, result: JSON::Any) | NamedTuple(id: JSON::Any, error: JSON::Any) ->) : Nil
    @@fault = fault
    method = message["method"].as_s
    if method == "textDocument/didOpen" && !message["params"]["textDocument"]["uri"].as_s.ends_with?("scale.cr")
      @@text = message["params"]["textDocument"]["text"].as_s
    elsif method == "textDocument/didChange"
      message["params"]["contentChanges"].as_a.each { |change| edit(change) }
    elsif method == "$/conformanceUnknown" && fault == "notification"
      Process.exit(3)
    end

    id = message["id"]? || return
    if fault == "id" && id.as_s?
      id = JSON::Any.new(7_i64)
    end

    code = error(method, message["params"]?)
    if code
      yield({id: id, error: JSON.parse({code: code, message: "Refused"}.to_json)})
    else
      yield({id: id, result: JSON.parse(result(method, message["params"]?).to_json)})
    end
  end

  # The exit code when the client says exit.
  def self.exit_code(fault : String) : Int32
    if fault == "exit"
      return 0
    end

    @@state == "down" ? (fault == "code" ? 2 : 0) : 1
  end

  private def self.edit(change)
    range = change["range"]?
    unless range
      @@text = change["text"].as_s
      return
    end

    first, last = %w[start end].map do |key|
      lines = @@text.lines(chomp: false)
      row = range[key]["line"].as_i
      column = range[key]["character"].as_i
      prefix = @@fault == "units" ? lines[row][0, column] : String.from_utf16(lines[row].to_utf16[0, column])
      lines[0, row].sum(&.size) + prefix.size
    end
    @@text = @@text[0, first] + change["text"].as_s + @@text[last..]
  end

  private def self.error(method, params)
    out_of_order(method) || unusable(method, params)
  end

  private def self.out_of_order(method)
    if @@state == "new" && method != "initialize"
      return @@fault == "early" ? nil : -32002
    end

    if @@state == "down"
      return @@fault == "late" ? nil : -32600
    end

    if method == "initialize" && @@state == "ready"
      @@fault == "twice" ? nil : -32600
    end
  end

  private def self.unusable(method, params)
    known = %w[initialize shutdown textDocument/hover textDocument/definition textDocument/documentSymbol textDocument/signatureHelp]
    if @@state == "down"
      return
    end

    if method == "textDocument/hover" && !params.try(&.["position"]?) && @@fault != "params"
      return -32602
    end

    known.includes?(method) || @@fault == "unknown" ? nil : -32601
  end

  private def self.result(method, params)
    case method
    when "initialize"
      @@state = "ready"
      encoding = @@fault == "encoding" ? "utf-8" : "utf-16"
      sync = @@fault == "full" ? 1 : 2
      {capabilities: {positionEncoding: encoding, textDocumentSync: sync, hoverProvider: true,
                      definitionProvider: @@fault != "bare", documentSymbolProvider: true, signatureHelpProvider: {} of String => String}}
    when "shutdown"
      @@state = "down"
      @@fault == "reply" ? {done: true} : nil
    when "textDocument/definition"     then definition(params)
    when "textDocument/documentSymbol" then symbols
    when "textDocument/signatureHelp"
      {signatures: [{label: "scale(value)", parameters: [{label: @@fault == "offsets" ? [6, 11] : "value"}]}]}
    end
  end

  private def self.span(row)
    {start: {line: row, character: 4}, end: {line: row, character: 15}}
  end

  # Resolve the second use, which exists only after both changes.
  private def self.definition(params)
    uri = params.try(&.["textDocument"]["uri"])
    row = @@text.lines.index!(&.starts_with?("def first_total"))
    used = @@text.lines.last == "label = \"💎\"; first_total + first_total"
    if @@fault == "links"
      return [{targetUri: uri, targetRange: span(row), targetSelectionRange: span(row)}]
    end

    [{uri: uri, range: span(used ? row : row + 3)}]
  end

  private def self.symbols
    if @@fault == "nested"
      return [{name: "first_total", kind: 12, range: span(1), selectionRange: span(1)}]
    end

    @@fault == "empty" ? nil : [{name: "first_total", kind: 12, location: {uri: "file:///main.cr", range: span(1)}}]
  end
end
