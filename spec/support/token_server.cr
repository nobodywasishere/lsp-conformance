module TokenServer
  @@version = 1
  @@attempt = 0
  @@edited = false
  @@literal = false

  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["SEMANTIC_TEST"].lchop("tokens-")
    params = message["params"]
    case message["method"]
    when "initialize"
      legend = {tokenTypes: %w[string comment number], tokenModifiers: [] of String}
      tokens = {legend: legend, full: {delta: mode != "disabled"}}
      sync = {openClose: true, change: mode == "full" ? 1 : 2}
      yield({id: message["id"], result: {capabilities: {semanticTokensProvider: tokens, textDocumentSync: sync}}})
    when "textDocument/didOpen"
      @@literal = params["textDocument"]["text"].as_s.includes?("💎")
    when "textDocument/didChange"
      @@version = params["textDocument"]["version"].as_i
      text = params["contentChanges"][0]["text"].as_s
      @@edited = text.includes?("\"x\"") || text.includes?("+ 34")
      @@attempt = 0
    when "textDocument/semanticTokens/full"
      yield({id: message["id"], result: full(mode)})
    when "textDocument/semanticTokens/full/delta"
      @@attempt += 1
      yield({id: message["id"], result: delta(mode)})
    when "shutdown"
      yield({id: message["id"], result: nil})
    end
  end

  private def self.data
    if @@literal
      @@edited ? [0, 12, 1, 0, 0] : [0, 11, 3, 2, 0]
    else
      @@edited ? [0, 10, 2, 2, 0] : [0, 8, 4, 1, 0]
    end
  end

  private def self.full(mode)
    if mode == "no-id"
      return JSON.parse({data: data}.to_json)
    end

    JSON.parse({resultId: "full:💎:#{@@version}", data: data}.to_json)
  end

  private def self.delta(mode)
    if @@version == 1
      return JSON.parse(%({"edits":[],"resultId":"unchanged"}))
    end

    if @@attempt == 1 || mode == "stuck"
      if reply = first_reply(mode)
        return reply
      end
    end

    values = data
    edits = [{start: 3, deleteCount: 1, data: [values[3]]},
             {start: 1, deleteCount: 2, data: values[1, 2]}]
    JSON.parse({edits: edits, resultId: "delta:#{@@version}"}.to_json)
  end

  private def self.first_reply(mode)
    case mode
    when "full", "no-next-id"
      full(mode == "no-next-id" ? "no-id" : mode)
    when "stale", "stuck"
      JSON.parse(%({"edits":[],"resultId":"delayed:#{@@version}"}))
    when "bounds"
      JSON.parse(%({"edits":[{"start":6,"deleteCount":1}],"resultId":"bad"}))
    when "overlap"
      JSON.parse(%({"edits":[{"start":1,"deleteCount":3},{"start":2,"deleteCount":1}]}))
    when "truncated"
      JSON.parse({data: data + [0], resultId: "bad"}.to_json)
    when "legend"
      JSON.parse({data: data + [0, 1, 1, 99, 0], resultId: "bad"}.to_json)
    when "ambiguous"
      JSON.parse({data: data, edits: [] of Int32, resultId: "bad"}.to_json)
    end
  end
end
