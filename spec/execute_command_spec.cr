require "spec"
require "./support/server"

# This client can only start the spec executable. Never take a command
# identifier or its arguments from a server response.
private class MockCommands
  METHOD   = "workspace/executeCommand"
  ALLOWED  = {"crystalFixture.echo", "crystalFixture.noop"}
  EXAMPLES = JSON.parse(File.read("protocol/execute_command.json")).as_a
  @model = WireModel.new

  def run(mode : String, examples : Array(JSON::Any) = EXAMPLES, &) : Nil
    File.tempfile("command-log") do |log|
      client = Client.new(LifecycleServer.command(log.path, "commands-#{mode}"), Dir.current)
      begin
        caps = {workspace: {executeCommand: {dynamicRegistration: false}}}
        init = client.request("initialize", {processId: Process.pid, rootUri: Client.file_uri(Dir.current), capabilities: caps})
        client.notify("initialized", {} of String => String)
        provider = init["capabilities"]["executeCommandProvider"]?
        statuses = examples.map { |example| exercise(client, provider, example) }
      ensure
        client.close
      end

      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      requests = messages.select { |message| message["method"]? == METHOD }
      yield statuses, requests.map(&.["params"])
    end
  end

  private def exercise(client, provider, example)
    params = example["params"]
    unless @model.valid?(METHOD, "params", params) && ALLOWED.includes?(params["command"].as_s)
      return "refused"
    end
    unless provider
      return "unsupported"
    end
    unless @model.valid_type?("ExecuteCommandOptions", provider)
      return "wrong"
    end
    unless provider["commands"].as_a.includes?(params["command"])
      return "unsupported"
    end

    result = client.request(METHOD, params, 1.second)
    if @model.valid?(METHOD, "result", result) && example["results"].as_a.includes?(result)
      "pass"
    else
      "wrong"
    end
  rescue ex : Client::ResponseError
    case ex.code
    when -32601 then "unsupported"
    when -32602 then "invalid arguments"
    else             "error"
    end
  end
end

describe "workspace/executeCommand" do
  it "preserves nested JSON, duplicates, argument order, empty arrays and omitted arguments" do
    %w[plain wrapped].each do |mode|
      MockCommands.new.run(mode) do |statuses, sent|
        statuses.should eq(["pass"] * 4)
        sent.should eq(MockCommands::EXAMPLES.map(&.["params"]))
        sent[2]["arguments"]?.should be_nil
        sent[3]["arguments"].as_a.should be_empty
      end
    end
  end

  it "skips absent and unrelated providers and flags malformed capabilities" do
    %w[absent unrelated malformed].each do |mode|
      MockCommands.new.run(mode) do |statuses, sent|
        sent.should be_empty
        statuses.uniq.should eq([mode == "malformed" ? "wrong" : "unsupported"])
      end
    end
  end

  it "sends only the subset explicitly advertised" do
    MockCommands.new.run("partial") do |statuses, sent|
      statuses.should eq(%w[pass pass unsupported unsupported])
      sent.map(&.["command"]).should eq(["crystalFixture.echo"] * 2)
    end
  end

  it "refuses advertised commands outside the allowlist and non-array arguments" do
    examples = JSON.parse(<<-JSON).as_a
      [
        {"params":{"command":"unrelated.command"}},
        {"params":{"command":"crystalFixture.echo.extra"}},
        {"params":{"command":"crystalFixture.echo","arguments":"bad"}}
      ]
      JSON
    MockCommands.new.run("plain", examples) do |statuses, sent|
      statuses.should eq(["refused"] * 3)
      sent.should be_empty
    end
  end

  it "rejects reordered values even when the response is valid LSPAny" do
    MockCommands.new.run("reordered") do |statuses, _|
      statuses.should eq(%w[wrong pass pass pass])
    end
  end

  it "distinguishes unsupported methods, invalid params and internal errors and continues after each" do
    {"unsupported" => "unsupported", "invalid" => "invalid arguments", "failed" => "error"}.each do |mode, expected|
      MockCommands.new.run(mode) do |statuses, sent|
        statuses.should eq([expected, expected, "pass", "pass"])
        sent.size.should eq(4)
      end
    end
  end
end
