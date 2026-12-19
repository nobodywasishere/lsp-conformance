require "spec"
require "../src/work_progress"
require "./support/server"

private def sequence(*values)
  progress = WorkProgress.new(WireModel.new)
  progress.create(JSON.parse(%({"token":"task"}))).should be_true
  values.each do |value|
    progress.receive(JSON.parse({token: "task", value: value}.to_json))
  end
  results = {} of String => String
  progress.summarize(results)
  results[WorkProgress::CREATE]
end

describe WorkProgress do
  it "does not advertise or act on server-created work outside lifecycle mode" do
    File.tempfile("progress") do |log|
      client = Client.new(LifecycleServer.command(log.path, "progress-race"), Dir.current)
      begin
        client.initialize_server(Dir.current)
        client.notify("initialized", {} of String => String)
        client.dispatch_pending(100.milliseconds)
      ensure
        client.close
      end

      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      messages.first["params"]["capabilities"].dig?("window", "workDoneProgress").should be_nil
      messages.find! { |msg| msg["id"]? == "create-0" }["error"]["code"].should eq(-32601)
      messages.none? { |msg| msg["method"]? == WorkProgress::CANCEL }.should be_true
    end
  end

  it "requires a title and typed optional fields and checks percentage bounds" do
    start = {kind: "begin", title: "Loading"}
    finish = {kind: "end"}
    sequence({kind: "begin"}, finish).should eq("wrong")
    sequence(start.merge(cancellable: "true"), finish).should eq("wrong")
    sequence(start.merge(percentage: 101), finish).should eq("wrong")
    sequence(start, {kind: "report", percentage: -1}, finish).should eq("wrong")
    sequence(start, {kind: "report", percentage: 1.5}, finish).should eq("wrong")
    sequence(start, finish.merge(message: false)).should eq("wrong")
    sequence(start, {kind: "report", percentage: 100, extra: "value"}, finish).should eq("pass")
  end

  it "rejects out-of-order, repeated and unknown phases without losing the error" do
    start = {kind: "begin", title: "Loading"}
    finish = {kind: "end"}
    sequence(finish).should eq("wrong")
    sequence(start, start, finish).should eq("wrong")
    sequence(start, finish, finish).should eq("wrong")
    sequence(start, {kind: "pause"}, finish).should eq("wrong")
    sequence(start, nil, finish).should eq("wrong")
    sequence(start).should eq("unobserved")
  end

  it "permits signed integer tokens and rejects reuse after end and out-of-range integers" do
    progress = WorkProgress.new(WireModel.new)
    params = JSON.parse(%({"token":-2147483648}))
    progress.create(params).should be_true
    progress.receive(JSON.parse(%({"token":-2147483648,"value":{"kind":"begin","title":"Query","cancellable":true}}))).should eq(-2147483648_i64)
    progress.receive(JSON.parse(%({"token":-2147483648,"value":{"kind":"end"}})))
    progress.pending?.should be_false
    progress.create(params).should be_false
    progress.create(JSON.parse(%({"token":2147483648}))).should be_false
    progress.create(JSON.parse(%({"token":null}))).should be_false
  end
end
