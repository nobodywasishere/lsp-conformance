module CommandServer
  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["LIFECYCLE_TEST"].lchop("commands-")
    id = message["id"]? || return
    case message["method"]
    when "initialize"
      commands = ["unrelated.command", "crystalFixture.echo.extra"]
      unless mode == "unrelated"
        commands << "crystalFixture.echo"
      end
      unless mode.in?("partial", "unrelated")
        commands << "crystalFixture.noop"
      end

      caps = case mode
             when "absent"    then JSON.parse("{}")
             when "malformed" then JSON.parse(%({"executeCommandProvider":{"commands":"crystalFixture.echo"}}))
             else                  JSON.parse({executeCommandProvider: {commands: commands}}.to_json)
             end
      yield({id: id, result: {capabilities: caps}})
    when "workspace/executeCommand"
      respond(mode, id, message["params"]) { |reply| yield reply }
    when "shutdown"
      yield({id: id, result: nil})
    end
  end

  private def self.respond(mode, id, params, &)
    case params["command"]
    when "crystalFixture.echo"
      args = params["arguments"]
      case mode
      when "wrapped"
        yield({id: id, result: {echo: args}})
      when "reordered"
        yield({id: id, result: args.as_a.reverse})
      when "unsupported"
        yield({id: id, error: {code: -32601, message: "Method not found"}})
      when "invalid"
        yield({id: id, error: {code: -32602, message: "Invalid arguments"}})
      when "failed"
        yield({id: id, error: {code: -32603, message: "Mock failure"}})
      else
        yield({id: id, result: args})
      end
    when "crystalFixture.noop"
      yield({id: id, result: nil})
    else
      raise "Unexpected command sent to mock"
    end
  end
end
