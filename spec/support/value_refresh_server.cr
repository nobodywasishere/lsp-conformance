module ValueRefreshServer
  FOLD  = "workspace/foldingRange/refresh"
  VALUE = "workspace/inlineValue/refresh"
  @@changed = false

  def self.receive(message : JSON::Any, mode : String, &) : Nil
    case message["method"]?
    when "initialize"
      sync = {openClose: true, change: mode == "full" ? 1 : 2}
      caps = {textDocumentSync: sync, foldingRangeProvider: mode != "value-only", inlineValueProvider: mode != "fold-only"}
      yield({id: message["id"], result: {capabilities: caps}})
    when "textDocument/didChange"
      @@changed = true
      unless mode == "silent"
        yield({id: "value", method: VALUE})
        yield({id: 73, method: FOLD})
      end
    when "textDocument/foldingRange"
      yield({id: message["id"], result: folds(mode)})
    when "textDocument/inlineValue"
      yield({id: message["id"], result: values(mode)})
    when "shutdown"
      yield({id: message["id"], result: nil})
    end
  end

  private def self.folds(mode)
    old = {startLine: 0, endLine: 5}
    current = {startLine: 0, endLine: 7}
    unless @@changed
      return JSON.parse([old].to_json)
    end

    case mode
    when "stale" then JSON.parse([{startLine: 0, endLine: 4}].to_json)
    when "mixed" then JSON.parse([current, old].to_json)
    when "wrong" then JSON.parse([{startLine: 1, endLine: 7}].to_json)
    when "empty" then JSON.parse("[]")
    when "full"  then JSON.parse([current].to_json)
    else
      JSON.parse([{startLine: 2, endLine: 3}, {startLine: 0, endLine: 6, kind: "region"}].to_json)
    end
  end

  private def self.values(mode)
    old = {range: span(3), text: "count = 40"}
    unless @@changed
      return JSON.parse([old].to_json)
    end

    current = {range: span(5), text: "42"}
    case mode
    when "stale" then JSON.parse([{range: span(3), caseSensitiveLookup: true}].to_json)
    when "mixed" then JSON.parse([current, old].to_json)
    when "wrong" then JSON.parse([{range: span(5), text: "total: 40"}].to_json)
    when "empty" then JSON::Any.new(nil)
    when "full"  then JSON.parse([current].to_json)
    when "expr"  then JSON.parse([{range: span(5), expression: "(total)"}].to_json)
    else
      JSON.parse([{range: span(5), caseSensitiveLookup: true, variableName: "total"}].to_json)
    end
  end

  private def self.span(line)
    {start: {line: line, character: 13}, end: {line: line, character: 18}}
  end
end
