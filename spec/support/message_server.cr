module MessageServer
  SCRIPTS   = JSON.parse(File.read(File.join(__DIR__, "../../protocol/messages.json")))
  DOCUMENTS = JSON.parse(File.read(File.join(__DIR__, "../../protocol/show_document.json")))
  EDITS     = JSON.parse(File.read(File.join(__DIR__, "../../protocol/apply_edit.json")))
  @@root = ""
  @@initial : JSON::Any?

  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["LIFECYCLE_TEST"].lchop("messages-")
    case message["method"]?
    when "initialize"
      @@root = message["params"]["rootUri"].as_s
      if mode == "early"
        @@initial = message["id"]
        emit(mode) { |packet| yield packet }
      else
        yield initialized(message["id"])
      end
    when "initialized"
      unless mode == "early"
        emit(mode) { |packet| yield packet }
      end
    when "shutdown"
      yield({id: message["id"], result: nil})
    else
      if id = @@initial
        if message["id"]? == 1 && message["result"]?
          @@initial = nil
          yield initialized(id)
        end
      end
    end
  end

  private def self.initialized(id)
    {id: id, result: {capabilities: {} of String => String}}
  end

  private def self.emit(mode, &)
    events = if mode.starts_with?("document-")
               requests(DOCUMENTS[mode.lchop("document-")], "window/showDocument")
             elsif mode.starts_with?("edit-")
               requests(EDITS[mode.lchop("edit-")], "workspace/applyEdit")
             else
               SCRIPTS[mode].as_a
             end
    events.each do |event|
      packet = {method: event["method"]}
      if params = event["params"]?
        packet = packet.merge(params: params)
      end
      if id = event["id"]?
        packet = packet.merge(id: id)
      end
      yield packet
    end
  end

  private def self.requests(script, method)
    path = URI.parse(@@root).path
    script.as_a.map do |event|
      message = JSON.parse(event.to_json.gsub("$root", @@root).gsub("$path", path))
      message.as_h["method"] = JSON::Any.new(method)
      message
    end
  end
end
