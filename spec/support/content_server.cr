module ContentServer
  METHOD = "workspace/textDocumentContent"
  URI_ID = "CRYSTAL-FIXTURE://WORKSPACE/%53tock%20%f0%9f%92%8e.cr"
  @@original : String?

  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["LIFECYCLE_TEST"].lchop("content-")
    case message["method"]?
    when "initialize"
      options = {id: "mirror", schemes: [mode == "other" ? "git" : "CRYSTAL-fixture"]}
      caps = mode == "dynamic" ? {} of String => String : {workspace: {textDocumentContent: options}}
      yield({id: message["id"], result: {capabilities: caps}})
    when "initialized"
      watcher = {watchers: [{globPattern: "**/*.cr", kind: 2}]}
      entries = [JSON.parse({id: "watch", method: "workspace/didChangeWatchedFiles", registerOptions: watcher}.to_json)]
      if mode == "dynamic"
        entries << JSON.parse({id: "mirror", method: METHOD, registerOptions: {schemes: ["git", "crystal-fixture"]}}.to_json)
      end
      yield({id: "register", method: "client/registerCapability", params: {registrations: entries}})
    when METHOD
      if mode == "early"
        yield refresh(URI_ID)
      end
      yield({id: message["id"], result: result(mode)})
    when "workspace/didChangeWatchedFiles"
      changed(mode) { |reply| yield reply }
    when "shutdown"
      yield({id: message["id"], result: nil})
    end
  end

  private def self.refresh(uri)
    {id: 93, method: "#{METHOD}/refresh", params: {uri: uri}}
  end

  private def self.changed(mode, &)
    case mode
    when "silent", "early"
      return
    when "foreign"
      yield refresh("#{URI_ID}?other")
    when "invalid"
      yield refresh(42)
    when "notification"
      yield({method: "#{METHOD}/refresh", params: {uri: URI_ID}})
    when "revoke"
      entries = [{id: "mirror", method: METHOD}]
      yield({id: "remove", method: "client/unregisterCapability", params: {unregisterations: entries}})
      yield refresh(URI_ID)
    else
      yield refresh(URI_ID)
    end
  end

  private def self.result(mode)
    text = File.read("Stock 💎.cr")
    previous = @@original
    @@original ||= text
    if mode == "bad-baseline" || (previous && mode == "malformed")
      return {text: 1}
    end
    if previous
      case mode
      when "stale" then text = previous
      when "wrong" then text = text.sub("delivered", "lost")
      end
    end
    {text: text.gsub("\n", "\r\n")}
  end
end
