require "./value_refresh_server"

module RefreshServer
  METHODS = %w[workspace/diagnostic/refresh workspace/semanticTokens/refresh
    workspace/inlayHint/refresh workspace/codeLens/refresh]
  @@changed = false

  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["LIFECYCLE_TEST"].lchop("refresh-")
    if mode.starts_with?("values-")
      ValueRefreshServer.receive(message, mode.lchop("values-")) { |reply| yield reply }
      return
    end

    case message["method"]?
    when "initialize"
      yield({id: message["id"], result: {capabilities: capabilities(mode)}})
    when "initialized"
      if mode == "early"
        yield({id: "initial", method: METHODS.first})
      end
    when "textDocument/didChange"
      @@changed = true
      callbacks(mode) { |request| yield request }
    when "shutdown"
      yield({id: message["id"], result: nil})
    else
      if message["method"]? && message["id"]?
        if mode == "nested" && @@changed && message["method"] == "textDocument/diagnostic"
          yield({id: "nested", method: METHODS.last})
        end
        yield({id: message["id"], result: result(message, mode)})
      end
    end
  end

  private def self.capabilities(mode)
    sync = mode == "full" ? 1 : {openClose: true, change: mode == "no-sync" ? 0 : 2}
    diagnostic = {identifier: "parcel", interFileDependencies: false, workspaceDiagnostics: false}
    if mode == "single"
      return {textDocumentSync: sync, diagnosticProvider: diagnostic}
    end

    legend = {tokenTypes: %w[string number], tokenModifiers: [] of String}
    {textDocumentSync: sync, diagnosticProvider: diagnostic, inlayHintProvider: true,
     semanticTokensProvider: {full: mode != "range", range: true, legend: legend}, codeLensProvider: {resolveProvider: true}}
  end

  private def self.callbacks(mode, &)
    case mode
    when "early", "silent"
      return
    when "nested"
      yield({id: 0, method: METHODS.first})
    when "notification"
      yield({method: METHODS.first})
    else
      METHODS.each_with_index do |method, index|
        yield({id: index, method: method, params: nil})
      end
      yield({id: "duplicate", method: METHODS.first})
    end
  end

  private def self.result(message, mode)
    if (mode == "missing" && @@changed) || (mode == "no-baseline" && !@@changed)
      return JSON::Any.new(nil)
    end

    provider_result(message, @@changed && mode != "stale")
  end

  private def self.provider_result(message, fresh)
    case message["method"]
    when "textDocument/diagnostic"
      diagnostics(fresh)
    when "textDocument/semanticTokens/full", "textDocument/semanticTokens/range"
      JSON.parse({data: fresh ? [2, 12, 1, 0, 0] : [2, 11, 3, 1, 0]}.to_json)
    when "textDocument/inlayHint"
      label = fresh ? [{value: ": "}, {value: "String"}] : ": Int32"
      JSON.parse([{position: {line: 2, character: 8}, label: label}].to_json)
    when "textDocument/codeLens"
      line = fresh ? 10 : 9
      range = {start: {line: line, character: 2}, end: {line: line, character: 4}}
      JSON.parse([{range: range, data: {test: line}}].to_json)
    when "codeLens/resolve"
      item = message["params"]
      item.as_h["command"] = JSON.parse({title: "▶", command: "mock.run", arguments: [item["data"]]}.to_json)
      item
    else
      JSON::Any.new(nil)
    end
  end

  private def self.diagnostics(fresh)
    if fresh
      range = {start: {line: 5, character: 0}, end: {line: 5, character: 5}}
      JSON.parse({kind: "full", items: [{severity: 1, message: "Type", range: range}]}.to_json)
    elsif @@changed
      JSON.parse(%({"kind":"unchanged","resultId":"original"}))
    else
      JSON.parse(%({"kind":"full","items":[],"resultId":"original"}))
    end
  end
end
