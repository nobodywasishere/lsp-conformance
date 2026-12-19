module WorkspaceDiagnosticServer
  @@fixed = false
  @@version = 1
  @@pull = 0

  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["SEMANTIC_TEST"].lchop("diagnostics-")
    case message["method"]
    when "initialize"
      provider = {identifier: "mock:💎", workspaceDiagnostics: mode != "disabled", interFileDependencies: mode != "local"}
      sync = {openClose: true, change: mode == "full" ? 1 : 2}
      yield({id: message["id"], result: {capabilities: {diagnosticProvider: provider, textDocumentSync: sync}}})
    when "textDocument/didChange"
      params = message["params"]
      @@fixed = !params["contentChanges"][0]["text"].as_s.includes?("\"42\"")
      @@version = params["textDocument"]["version"].as_i
    when "workspace/diagnostic"
      @@pull += 1
      params = message["params"]
      main = main_report(mode, params)
      amount = {uri: "file:///amount.cr", version: @@version, kind: "full", items: [] of JSON::Any}
      unless mode == "full"
        amount = amount.merge(resultId: "dependency:#{@@version}")
      end

      items = [JSON.parse(amount.to_json)]
      if mode == "full"
        items.unshift(main)
      elsif mode != "omitted"
        token = params["partialResultToken"]
        yield(progress(token, main))
        yield(progress("unrelated", JSON.parse(%({"uri":"file:///main.cr","kind":"unknown"}))))
      end

      if mode == "broken" && @@pull == 1
        items << JSON.parse(%({"uri":"file:///amount.cr","kind":"full","items":false}))
      end

      yield({id: message["id"], result: {items: items}})
    when "shutdown"
      yield({id: message["id"], result: nil})
    end
  end

  private def self.progress(token, report)
    {method: "$/progress", params: {token: token, value: {items: [report]}}}
  end

  private def self.main_report(mode, params)
    base = {uri: "file://localhost/main.cr", version: mode == "old" ? 0 : nil}
    previous = params["previousResultIds"].as_a.find { |entry| entry["uri"] == base[:uri] }
    if mode == "rotate" && @@pull == 2
      return JSON.parse(base.merge(kind: "unchanged", resultId: "rotated").to_json)
    end

    id = @@fixed ? "clean" : "error:💎"
    stale = mode == "late" && @@pull == 4
    if mode == "orphan" || stale || previous.try(&.["value"]) == id
      return JSON.parse(base.merge(kind: "unchanged", resultId: stale ? "error:💎" : id).to_json)
    end

    full_report(mode, base, id)
  end

  private def self.full_report(mode, base, id)
    items = [] of JSON::Any
    if @@fixed && mode == "partial"
      items << diagnostic("warning")
    elsif !@@fixed
      items << diagnostic(mode)
    end

    full = base.merge(kind: "full", items: items)
    if mode == "full" || (mode == "rotate" && @@pull == 3)
      return JSON.parse(full.to_json)
    end

    JSON.parse(full.merge(resultId: id).to_json)
  end

  private def self.diagnostic(mode)
    line = mode == "misplaced" ? 1 : 2
    range = {start: {line: line, character: 0}, end: {line: line, character: 5}}
    item = {range: range, message: "incompatible assignment"}
    if mode == "unspecified"
      return JSON.parse(item.to_json)
    end

    JSON.parse(item.merge(severity: mode == "warning" ? 2 : 1).to_json)
  end
end
