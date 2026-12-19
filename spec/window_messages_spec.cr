require "spec"
require "./support/server"

describe WindowMessages do
  it "round-trips a selected action including opaque extensions despite duplicate titles" do
    File.tempfile("message-actions") do |log|
      registry = Registrations.new(Dir.current)
      registry.messages.action_index = 1
      client = Client.new(LifecycleServer.command(log.path, "messages-actions"), Dir.current)
      client.registrations = registry
      begin
        client.initialize_server(Dir.current)
        client.notify("initialized", {} of String => String)
        client.dispatch_pending(100.milliseconds)
      ensure
        client.close
      end

      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      replies = messages.select(&.["result"]?)
      replies.size.should eq(5)
      replies.each do |reply|
        registry.model.valid?(WindowMessages::REQUEST, "result", reply["result"]).should be_true
      end
      chosen = replies.find! { |reply| reply["id"] == "choose" }["result"]
      offered = MessageServer::SCRIPTS["actions"].as_a.find! { |msg| msg["id"] == "choose" }
      chosen.should eq(offered["params"]["actions"][1])
      chosen["data"]["index"].should eq(2)
      replies.find! { |reply| reply["id"] == "debug" }["result"]["title"].should eq("Less")
      replies.count(&.["result"].raw.nil?).should eq(3)
    end
  end

  it "checks each severity independently for all window methods and rejects invalid values" do
    model = WireModel.new
    [WindowMessages::LOG, WindowMessages::SHOW, WindowMessages::REQUEST].each do |method|
      [1, 2, 3, 4, 5, 0, -1, 6, 2.5, "warning", nil].each do |severity|
        probe = WindowMessages.new(model)
        packet = JSON.parse({jsonrpc: "2.0", method: method, params: {type: severity, message: "text"}}.to_json)
        if method == WindowMessages::REQUEST
          packet.as_h["id"] = JSON::Any.new("test")
        end
        probe.receive(packet) { |_| }
        results = {} of String => String
        probe.summarize(results)
        results[method].should eq(severity.in?(1, 2, 3, 4, 5) ? "pass" : "wrong")
      end
    end
  end

  it "distinguishes an explicit null telemetry payload from absent params" do
    model = WireModel.new
    [true, false].each do |present|
      packet = JSON.parse({jsonrpc: "2.0", method: WindowMessages::TELEMETRY}.to_json)
      if present
        packet.as_h["params"] = JSON::Any.new(nil)
      end
      probe = WindowMessages.new(model)
      probe.receive(packet) { |_| fail "Telemetry must not receive a reply" }
      results = {} of String => String
      probe.summarize(results)
      results[WindowMessages::TELEMETRY].should eq(present ? "pass" : "wrong")
    end
  end
end
