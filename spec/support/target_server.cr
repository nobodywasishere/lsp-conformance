module TargetServer
  TARGETS = %w[x86_64-unknown-linux-gnu aarch64-unknown-linux-gnu x86_64-apple-macosx12.0]
  @@sources = {} of String => Array(String)
  @@targets = {} of String => String
  @@seen = Set(String).new

  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["LIFECYCLE_TEST"].lchop("targets-")
    case message["method"]?
    when "initialize"
      yield({id: message["id"], result: {capabilities: capabilities(mode)}})
    when "textDocument/didOpen"
      doc = message["params"]["textDocument"]
      uri = doc["uri"].as_s
      @@sources[uri] = doc["text"].as_s.lines
      unless mode.in?("silent", "lazy") || (mode == "partial" && @@sources.size == 2)
        yield query(uri, mode)
      end
    when "textDocument/hover"
      uri = message["params"]["textDocument"]["uri"].as_s
      if mode == "lazy" && !@@targets.has_key?(uri)
        yield query(uri, mode)
      end
      yield({id: message["id"], result: hover(message["params"], mode)})
    when "shutdown"
      yield({id: message["id"], result: nil})
    else
      if values = message["result"]?
        value = values[0]
        @@targets[message["id"].as_s] = mode == "parent" ? value["target"].as_s : value.as_s
      end
    end
  end

  private def self.query(uri, mode)
    section = mode == "parent" ? "crystalFixture" : "crystalFixture.target"
    scope = uri.sub("file:///", "file://localhost/").sub("target-", "%74arget-")
    items = [{scopeUri: scope, section: section}]
    {id: uri, method: "workspace/configuration", params: {items: items}}
  end

  private def self.capabilities(mode)
    targets = case mode
              when "single" then [TARGETS.first, TARGETS.first, "unknown-target"]
              when "pair"   then TARGETS.first(2)
              else               TARGETS.reverse
              end
    experimental = mode == "foreign" ? false : {crystalFixture: {targets: targets}}
    {textDocumentSync: {openClose: mode != "closed", change: 2},
     hoverProvider: mode != "blind", experimental: experimental}
  end

  private def self.hover(params, mode)
    uri = params["textDocument"]["uri"].as_s
    position = params["position"]
    line = @@sources[uri][position["line"].as_i]
    name = line[position["character"].as_i..]
    target = @@targets[uri]? || TARGETS.first
    if mode == "leak"
      target = TARGETS.first
    end
    if mode == "late" && @@seen.add?(uri)
      return {contents: "Bool"}
    end

    case name
    when "platform"
      type = target.includes?("apple") ? "(Symbol|Int32)" : "Nil | String"
      if mode == "subset"
        type = "String"
      end
      {contents: {kind: "markdown", value: "```crystal\nplatform : #{type}\n```"}}
    when "processor"
      unless mode == "missing"
        {contents: target.starts_with?("aarch64") ? "UInt64" : "Int64"}
      end
    end
  end
end
