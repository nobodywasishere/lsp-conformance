module ProgressServer
  CREATE = "window/workDoneProgress/create"
  CANCEL = "window/workDoneProgress/cancel"
  @@replies = 0

  def self.receive(message : JSON::Any, &) : Nil
    name = ENV["LIFECYCLE_TEST"].lchop("progress-")
    script = JSON.parse(File.read(File.join(__DIR__, "../../protocol/progress.json")))[name]
    tokens = script["tokens"].as_a
    case message["method"]?
    when "initialize"
      yield({id: message["id"], result: {capabilities: {} of String => String}})
    when "initialized"
      tokens.each_with_index do |token, index|
        yield({id: "create-#{index}", method: CREATE, params: {token: token}})
      end
    when CANCEL
      if events = script["onCancel"]?
        events.as_a.each { |event| yield progress(event) }
      end
    when "shutdown"
      yield({id: message["id"], result: nil})
    else
      if message["id"]?.try(&.as_s?).try(&.starts_with?("create-"))
        @@replies += 1
        if @@replies == tokens.size
          script["events"].as_a.each { |event| yield progress(event) }
        end
      end
    end
  end

  private def self.progress(event)
    {method: "$/progress", params: {token: event[0], value: event[1]}}
  end
end
