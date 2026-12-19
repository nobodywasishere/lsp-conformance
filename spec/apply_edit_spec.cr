require "spec"
require "../src/lifecycle_run"
require "./support/server"

private def edit_session(mode : String, &)
  root = File.tempname("edit workspace")
  Dir.mkdir(root)
  log = File.join(root, "log")
  client = Client.new(LifecycleServer.command(log, "messages-edit-#{mode}"), root)
  begin
    run = LifecycleRun.new(client, root, 100.milliseconds)
    run.exercise
  ensure
    client.close
  end

  registry = client.registrations || fail "Expected lifecycle capabilities"
  primary = File.join(root, FolderRun::FILE)
  display = File.join(root, ShowDocument::FILE)
  File.read(primary).should eq(LifecycleFixture.load("primary").text)
  File.read(display).should eq(LifecycleFixture.load("display").text)
  File.exists?(File.join(root, "unwanted.cr")).should be_false
  buffers = registry.display.buffers
  first = buffers[primary] || fail "Missing inventory"
  second = buffers[display] || fail "Missing display"

  messages = File.read_lines(log).map { |line| JSON.parse(line) }
  caps = messages.first["params"]["capabilities"]["workspace"]
  caps["applyEdit"].as_bool.should be_true
  caps["workspaceEdit"]["documentChanges"].as_bool.should be_true
  caps["workspaceEdit"]["failureHandling"].should eq("transactional")
  caps["workspaceEdit"]["resourceOperations"]?.should be_nil
  replies = messages.reject(&.["method"]?)
  replies.each do |reply|
    if result = reply["result"]?
      registry.model.valid?(ApplyEdit::METHOD, "result", result).should be_true
      unless result["applied"].as_bool
        result["failureReason"].as_s.should_not be_empty
      end
    end
  end
  yield run.results[ApplyEdit::METHOD], replies, first, second
ensure
  if root
    FileUtils.rm_rf(root)
  end
end

describe ApplyEdit do
  it "produces identical text for URI maps, versioned and null-version edits, annotations and CRLF replacements" do
    %w[changes versioned].each do |mode|
      edit_session(mode) do |status, replies, first, second|
        status.should eq("pass")
        replies.size.should eq(1)
        replies.first["id"].should eq(mode == "changes" ? 0 : "replace")
        replies.first["result"].should eq(JSON.parse(%({"applied":true})))
        first.should eq({text: "class GardenInventory\nend\n", version: 2})
        second.should eq({text: "class ShelfDisplay\n  LABEL = \"💎 Ready!\"\nend\n", version: 2})
      end
    end
  end

  it "rejects stale and future versions atomically and accepts the next current version" do
    edit_session("versions") do |status, replies, first, second|
      status.should eq("stale")
      replies.map(&.["id"]).should eq([1, 2, 3, 4])
      replies.map(&.["result"]["applied"].as_bool).should eq([true, false, false, true])
      replies[1]["result"]["failedChange"].should eq(1)
      replies[2]["result"]["failedChange"].should eq(0)
      first.should eq({text: "class FreshInventory\nend\n", version: 3})
      second.should eq({text: LifecycleFixture.load("display").text, version: 1})
    end
  end

  it "refuses resource operations, out-of-scope paths, snippets and confirmation without side effects" do
    edit_session("unsafe") do |status, replies, first, second|
      status.should eq("refused")
      replies.map(&.["id"]).should eq(%w[create rename delete unknown remote traversal confirm snippet])
      replies.each { |reply| reply["result"]["applied"].as_bool.should be_false }
      replies[2]["result"]["failedChange"].should eq(1)
      replies[3]["result"]["failedChange"]?.should be_nil
      first.should eq({text: LifecycleFixture.load("primary").text, version: 1})
      second.should eq({text: LifecycleFixture.load("display").text, version: 1})
    end
  end

  it "rolls back unordered maps with overlapping ranges, split surrogates or impossible positions" do
    edit_session("ranges") do |status, replies, first, second|
      status.should eq("wrong")
      replies.map(&.["id"]).should eq(%w[overlap surrogate reversed line])
      replies.each do |reply|
        reply["result"]["applied"].as_bool.should be_false
        reply["result"]["failedChange"]?.should be_nil
      end
      first.should eq({text: LifecycleFixture.load("primary").text, version: 1})
      second.should eq({text: LifecycleFixture.load("display").text, version: 1})
    end
  end

  it "rejects malformed requests, never answers notifications and preserves versions" do
    edit_session("invalid") do |status, replies, first, second|
      status.should eq("wrong")
      replies.map(&.["id"].raw).should eq(["missing", "version", "text", nil])
      replies.map(&.["error"]["code"]).should eq([-32602, -32602, -32602, -32600])
      first[:version].should eq(1)
      second[:version].should eq(1)
    end
  end

  it "acknowledges an empty edit without claiming a changed buffer" do
    edit_session("empty") do |status, replies, first, second|
      status.should eq("unobserved")
      replies.first["result"]["applied"].as_bool.should be_true
      first[:version].should eq(1)
      second[:version].should eq(1)
    end
  end

  it "uses staged versions and coordinates for successive ordered edits to the same buffer" do
    edit_session("ordered") do |status, replies, first, _|
      status.should eq("pass")
      replies.first["result"]["applied"].as_bool.should be_true
      first.should eq({text: "class NewStock\nend\n", version: 3})
    end
  end

  it "rejects ambiguous unordered aliases and unresolved annotations" do
    edit_session("ambiguous") do |status, replies, first, _|
      status.should eq("wrong")
      replies.map(&.["id"]).should eq(%w[aliases unresolved])
      replies.each { |reply| reply["result"]["applied"].as_bool.should be_false }
      first.should eq({text: LifecycleFixture.load("primary").text, version: 1})
    end
  end

  it "only advertises and accepts edits in lifecycle sessions" do
    File.tempfile("edit-log") do |log|
      client = Client.new(LifecycleServer.command(log.path, "messages-edit-changes"), Dir.current)
      begin
        client.initialize_server(Dir.current)
        client.notify("initialized", {} of String => String)
        client.dispatch_pending(100.milliseconds)
      ensure
        client.close
      end
      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      messages.first["params"]["capabilities"]["workspace"]["applyEdit"]?.should be_nil
      messages.find!(&.["error"]?)["error"]["code"].should eq(-32601)
    end
  end
end
