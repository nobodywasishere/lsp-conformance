require "spec"
require "./support/server"
require "../src/wire_run"

describe WireRun do
  it "separates an incorrect success for an unknown request from connection recovery" do
    root = File.tempname("wire-spec")
    Dir.mkdir(root)
    File.touch(File.join(root, "wire-test"))
    File.touch(File.join(root, "unknown-success"))
    client = Client.new(TestServer.command, root)
    output = IO::Memory.new
    run = WireRun.new(client, root, output)
    run.exercise
    output.to_s.should contain("$/conformanceUnknown: invalid")
    run.counts["method-not-found"].should eq(0)
    run.counts["recovered"].should eq(1)
  ensure
    client.try(&.close)
    if root
      FileUtils.rm_rf(root)
    end
  end

  it "separates valid, empty, unavailable, malformed and error responses and forwards inherited completion data" do
    root = File.tempname("wire-spec")
    Dir.mkdir(root)
    File.touch(File.join(root, "wire-test"))
    log = File.join(root, "messages")
    client = Client.new(TestServer.command(log), root)
    run = WireRun.new(client, root)
    run.exercise
    run.counts["method-not-found"].should eq(1)
    run.counts["recovered"].should eq(1)
    run.counts["received"].should eq(1)
    run.counts["completed"].should eq(1)
    run.counts["valid"].should eq(3)
    run.counts["empty"].should eq(1)
    run.counts["invalid"].should eq(1)
    run.counts["rpc-error"].should eq(1)
    run.counts["no-input"].should eq(1)
    run.counts["unsupported"].should eq(40)
    client.close
    client = nil

    messages = File.read_lines(log).map { |line| JSON.parse(line) }
    methods = messages.compact_map(&.["method"]?.try(&.as_s))
    methods.should_not contain("codeLens/resolve")
    methods.should_not contain("workspace/executeCommand")
    methods.should contain("textDocument/willSave")
    cancel = messages.index! { |msg| msg["method"]? == "$/cancelRequest" }
    messages[cancel]["params"]["id"].should eq(messages[cancel - 1]["id"])
    messages[cancel + 1]["method"].should eq("textDocument/hover")
    unknown = messages.index! { |msg| msg["method"]? == "$/conformanceUnknown" }
    messages[unknown - 1]["method"].should eq("$/conformanceNotice")
    messages[unknown - 1]["id"]?.should be_nil
    messages[unknown]["id"].as_i.should be > 0
    messages[unknown + 1]["method"].should eq("textDocument/hover")

    resolve = messages.find! { |msg| msg["method"]? == "completionItem/resolve" }
    resolve["params"].should eq(JSON.parse(%({"label":"paint","data":[42]})))
    save = messages.find! { |msg| msg["method"]? == "textDocument/didSave" }
    save["params"]["text"]?.should be_nil
  ensure
    client.try(&.close)
    if root
      FileUtils.rm_rf(root)
    end
  end
end
