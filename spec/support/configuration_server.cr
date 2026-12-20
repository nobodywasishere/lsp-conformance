module ConfigurationServer
  CHANGE = "workspace/didChangeConfiguration"
  KEY    = "crystalFixture.compileFlags"
  @@root = ""
  @@changed = false
  @@labels = false
  @@control = false
  @@lagging = false
  @@answered = false

  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["LIFECYCLE_TEST"].lchop("settings-")
    case message["method"]?
    when "initialize"
      @@root = message["params"]["rootUri"].as_s.sub("file:///", "file://localhost/")
      caps = {textDocumentSync: 2, hoverProvider: mode != "blind"}
      yield({id: message["id"], result: {capabilities: caps}})
    when "initialized"
      setup(mode) { |request| yield request }
    when CHANGE
      @@changed = true
      @@lagging = mode == "late"
      unless mode == "ignored"
        yield query("updated", mode)
      end
    when "textDocument/hover"
      unless ignore_hover?(message, mode)
        yield({id: message["id"], result: hover(message, mode)})
      end
    when "shutdown"
      yield({id: message["id"], result: nil})
    else
      if message["id"]?.in?("initial", "updated") && message["result"]?
        apply(message["result"], mode)
      end
    end
  end

  private def self.setup(mode, &)
    unless mode == "pull-only"
      section = case mode
                when "foreign" then "crystalFixtureOther"
                when "list"    then ["other", KEY]
                when "invalid" then [3]
                else                "crystalFixture"
                end
      entry = JSON.parse({id: "config", method: CHANGE, registerOptions: {section: section}}.to_json)
      if mode == "all"
        entry.as_h.delete("registerOptions")
      end
      yield({id: "register", method: "client/registerCapability", params: {registrations: [entry]}})
    end
    if mode == "revoke"
      entries = [{id: "config", method: CHANGE}]
      yield({id: "remove", method: "client/unregisterCapability", params: {unregisterations: entries}})
    end
    unless mode == "silent"
      yield query("initial", mode)
    end
  end

  private def self.query(id, mode)
    target = "#{@@root}/%73tock%20labels.cr"
    items = [
      {section: "unrelated"},
      {scopeUri: target, section: KEY},
      {scopeUri: "#{@@root}/reserve.cr", section: "crystalFixture"},
      {section: KEY},
      {scopeUri: target},
      {scopeUri: target, section: KEY},
    ]
    if mode == "malformed"
      return {id: id, method: "workspace/configuration", params: {items: [{section: 1}]}}
    end
    {id: id, method: "workspace/configuration", params: {items: items}}
  end

  private def self.apply(values, mode)
    unless mode == "stale"
      @@labels = values[1].as_a.includes?("fixture_labels")
    end
    @@control = values[2]["compileFlags"].as_a.includes?("fixture_labels")
  end

  private def self.ignore_hover?(message, mode)
    unless @@changed && message["params"]["textDocument"]["uri"].as_s.ends_with?("labels.cr")
      return false
    end

    ignore = mode == "no-reply" || (mode == "retry-timeout" && @@answered)
    @@answered = true
    ignore
  end

  private def self.hover(message, mode)
    control = message["params"]["textDocument"]["uri"].as_s.ends_with?("/reserve.cr")
    if control
      return {contents: @@control || (mode == "leak" && @@labels) ? "String" : "Int32"}
    end
    type = @@labels ? "String" : "Int32"
    if @@lagging && @@labels
      @@lagging = false
      type = "Int32"
    elsif mode.in?("wrong", "retry-timeout") && @@changed
      type = "Symbol"
    elsif mode == "no-baseline" && !@@changed
      type = "Float64"
    end
    {contents: {kind: "markdown", value: "```crystal\nstock : #{type}\n```"}}
  end
end
