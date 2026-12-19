module TraceServer
  SCRIPTS = JSON.parse(File.read(File.join(__DIR__, "../../protocol/trace.json")))
  @@phase = "initial"
  @@verbose_seen = false

  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["LIFECYCLE_TEST"].lchop("trace-")
    symbols = mode != "fallback"
    script = SCRIPTS[symbols ? mode : "minimal"]
    case message["method"]?
    when "initialize"
      yield({id: message["id"], result: {capabilities: {workspaceSymbolProvider: symbols}}})
    when "initialized"
      emit(script, "initial") { |trace| yield trace }
    when "$/setTrace"
      phase = next_phase(message["params"]["value"].as_s)
      if phase != @@phase
        emit(script, "before#{phase.capitalize}") { |trace| yield trace }
      end
      @@phase = phase
      unless symbols
        emit(script, phase) { |trace| yield trace }
      end
    when "workspace/symbol"
      emit(script, @@phase) { |trace| yield trace }
      yield({id: message["id"], result: [] of String})
    when "shutdown"
      yield({id: message["id"], result: nil})
    end
  end

  private def self.next_phase(level)
    case level
    when "verbose"
      @@verbose_seen = true
      "verbose"
    when "messages"
      @@verbose_seen ? "downgrade" : "messages"
    else
      "disabled"
    end
  end

  private def self.emit(script, phase, &)
    yield({method: "window/logMessage", params: {type: 4, message: "ordinary log"}})
    script[phase]?.try &.as_a.each do |params|
      trace = {method: "$/logTrace", params: params}
      if ENV["LIFECYCLE_TEST"] == "trace-request"
        yield trace.merge(id: "trace-id")
      else
        yield trace
      end
    end
  end
end
