require "spec"
require "../src/benchmark"
require "../src/report"
require "./support/server"

describe MemorySampler do
  it "sums descendants irrespective of row order and excludes unrelated processes" do
    snapshot = "  9 4 50\n4 1 25\n88 1 200\n2 4 12\n5 9 3\n"
    MemorySampler.tree_rss(4_i64, snapshot).should eq(90)
    MemorySampler.tree_rss(9_i64, snapshot).should eq(53)
    MemorySampler.tree_rss(1_i64, snapshot).should eq(0)
  end

  it "measures the live tree with ps" do
    sampler = MemorySampler.new(Process.pid.to_i64, tree: true)
    sampler.sample.should be > 0
  ensure
    sampler.try(&.stop)
  end

  it "keeps the maximum observed resident memory across samples" do
    sampler = MemorySampler.new(Process.pid.to_i64)
    first = sampler.sample
    second = sampler.sample

    first.should be > 0
    sampler.peak.should be >= Math.max(first, second)
  ensure
    sampler.try(&.stop)
  end
end

describe Document do
  it "shifts the cursor and destination, then restores both" do
    check = Check.new(1, 2, "definition", "target")
    doc = Document.new("a.cr", "file:///a.cr", "x = 1\np x", [check])
    origin = {line: 0, character: 0}
    next_line = {line: 1, character: 0}

    insert = doc.change(incremental: true)
    insertion = {start: origin, end: origin}
    insert[:contentChanges].should eq([{range: insertion, text: "\n"}])
    insert[:textDocument][:version].should eq(2)
    doc.adjusted(check).should eq(Check.new(2, 2, "definition", "target"))

    remove = doc.change(incremental: true)
    deletion = {start: origin, end: next_line}
    remove[:contentChanges].should eq([{range: deletion, text: ""}])
    remove[:textDocument][:version].should eq(3)
    doc.adjusted(check).should eq(check)
  end

  it "sends complete text for full sync and keeps hover expectations" do
    check = Check.new(0, 0, "hover", "Int32")
    doc = Document.new("a.cr", "file:///a.cr", "42", [check])

    change = doc.change(incremental: false)
    change[:contentChanges].should eq([{text: "\n42"}])
    doc.adjusted(check).should eq(Check.new(1, 0, "hover", "Int32"))

    restore = doc.change(incremental: false)
    restore[:contentChanges].should eq([{text: "42"}])
    doc.offset.should eq(0)
  end
end

describe Suite do
  it "sends the requested rename name, reference context and full document edits" do
    File.tempfile("messages") do |log|
      client = Client.new(TestServer.command(log.path), Dir.current)
      checks = [
        Check.new(0, 0, "references", "variable"),
        Check.new(0, 0, "rename", "total -> variable"),
      ]
      labels = {"variable" => Label.new(0, 0, 1)}
      doc = Document.new("a.cr", "file:///a.cr", "x = 1", checks, labels)
      caps = JSON.parse(%({"renameProvider":true,"referencesProvider":true,"textDocumentSync":{"change":1}}))

      begin
        Suite.new(client, caps, [doc], false, IO::Memory.new).run
      ensure
        client.close
      end

      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      messages[1]["params"]["context"]["includeDeclaration"].as_bool.should be_true
      messages[2]["params"]["newName"].should eq("total")

      changes = messages.select { |message| message["method"]? == "textDocument/didChange" }
      first_edit = changes.first["params"]["contentChanges"][0]
      first_edit["text"].should eq("\nx = 1")
      first_edit["range"]?.should be_nil
    end
  end

  it "exercises both line offsets for every timed check after filtering unsupported checks" do
    File.tempfile("messages") do |log|
      checks = [
        Check.new(0, 0, "hover.type", "Int32"),
        Check.new(0, 0, "completion.includes", "value"),
        Check.new(2, 0, "hover.type", "Int32"),
      ]
      doc = Document.new("a.cr", "file:///a.cr", "42\n\n43", checks)
      caps = JSON.parse(%({"hoverProvider":true,"textDocumentSync":2}))
      client = Client.new(TestServer.command(log.path), Dir.current)

      begin
        Suite.new(client, caps, [doc], false, nil).run
      ensure
        client.close
      end

      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      lines = messages.each_cons_pair.compact_map do |change, query|
        if change["method"]? == "textDocument/didChange"
          query["params"]["position"]["line"].as_i
        end
      end
      lines.to_a.tally.should eq({0 => 8, 1 => 8, 2 => 8, 3 => 8})
    end
  end

  it "keeps cold queries separate from warm and edit samples" do
    with_client do |client|
      checks = [
        Check.new(0, 0, "hover.type", "Int32"),
        Check.new(0, 0, "hover.type", "String"),
        Check.new(0, 0, "completion.includes", "value"),
      ]
      doc = Document.new("a.cr", "file:///a.cr", "42", checks)
      caps = client.initialize_server(Dir.current)
      suite = Suite.new(client, caps, [doc], false, IO::Memory.new)

      suite.run

      suite.first_ms.should_not be_nil
      suite.counts.should eq({"pass" => 1, "wrong" => 1, "unsupported" => 1})
      suite.warm_total.should eq(Suite::ROUNDS * 2)
      suite.edit_total.should eq(Suite::ROUNDS * 2)
      suite.warm.size.should eq(Suite::ROUNDS)
      suite.edits.size.should eq(Suite::ROUNDS)
      doc.offset.should eq(0)
    end
  end

  it "keeps other answers after a request times out" do
    with_client do |client|
      checks = [
        Check.new(0, 0, "hover.type", "Int32"),
        Check.new(TestServer::SILENT_LINE, 0, "hover.type", "Int32"),
        Check.new(1, 0, "hover.type", "Int32"),
      ]
      doc = Document.new("a.cr", "file:///a.cr", "42\n42", checks)
      output = IO::Memory.new
      suite = Suite.new(client, JSON.parse(%({"hoverProvider":true})), [doc], false, output, 200.milliseconds)
      suite.run(check_only: true)

      suite.counts.should eq({"pass" => 2, "unanswered" => 1})
      suite.outcomes.map(&.status).should eq(%w[pass unanswered pass])
      suite.failure.should be_nil
      output.to_s.should contain("Timeout: textDocument/hover")
    end
  end

  it "scores the settled answer and keeps the first one" do
    with_client do |client|
      checks = [0, TestServer::LATE_LINE, TestServer::FLEETING_LINE, 1].map do |line|
        Check.new(line, 0, "hover.type", line == 1 ? "String" : "Int32")
      end
      doc = Document.new("a.cr", "file:///a.cr", "42\n42", checks)
      output = IO::Memory.new
      caps = JSON.parse(%({"hoverProvider":true}))
      suite = Suite.new(client, caps, [doc], false, output, settle: 400.milliseconds)
      suite.run(check_only: true)

      suite.outcomes.map(&.first).should eq(%w[pass missing missing wrong])
      suite.outcomes.map(&.status).should eq(%w[pass pass missing wrong])
      suite.counts.should eq({"pass" => 2, "missing" => 1, "wrong" => 1})
      suite.features["hover"].should eq(suite.counts)
      output.to_s.should contain("a.cr:93 hover.type → Int32: settled on pass")

      report = Report.new(check_only: true)
      report.add("mock", suite, 1.0, 0, 0)
      table = IO::Memory.new
      report.print(table)
      table.to_s.should contain("| End RSS MiB | Pass at first |")
      table.to_s.should contain("| - | - | 1 |")
    end
  end

  it "asks again for a completion list that is still incomplete" do
    with_client do |client|
      check = Check.new(TestServer::LATE_LINE, 0, "completion.visible", "paint -> erase")
      doc = Document.new("a.cr", "file:///a.cr", "42", [check])
      caps = JSON.parse(%({"completionProvider":{}}))
      suite = Suite.new(client, caps, [doc], false, nil, settle: 1.second)
      suite.run(check_only: true)
      suite.outcomes.map { |outcome| {outcome.first, outcome.status} }.should eq([{"unobserved", "pass"}])
    end
  end

  it "stops asking a stalled server and scores each remaining marker once" do
    with_client do |client|
      silent = (0..5).map { |column| Check.new(TestServer::SILENT_LINE, column, "hover.type", "Int32") }
      checks = [Check.new(0, 0, "hover.type", "Int32")] + silent + [Check.new(0, 0, "definition", "a")]
      after = Check.new(0, 1, "hover.type", "String")
      doc = Document.new("a.cr", "file:///a.cr", "42", checks, after_checks: [after])
      suite = Suite.new(client, JSON.parse(%({"hoverProvider":true})), [doc], false, nil, 50.milliseconds)
      suite.run(check_only: true)

      suite.counts.should eq({"pass" => 1, "unanswered" => 6, "unsupported" => 1})
      suite.outcomes.size.should eq(checks.size)
      suite.failure.should eq("No reply to 3 requests in a row")
      suite.freshness.map { |sample| {sample.location, sample.first_status} }.should eq([{"a.cr:1 hover", "timeout"}])
    end
  end

  it "keeps answers given before the server exits" do
    with_client do |client|
      checks = [0, TestServer::CRASH_LINE, 1, 2].map { |line| Check.new(line, 0, "hover.type", "Int32") }
      doc = Document.new("a.cr", "file:///a.cr", "42", checks)
      suite = Suite.new(client, JSON.parse(%({"hoverProvider":true})), [doc], false, nil)
      suite.run

      suite.counts.should eq({"pass" => 1, "unanswered" => 3})
      suite.failure.to_s.should start_with("Connection lost")
      suite.warm_total.should eq(0)
    end
  end

  it "reports a request error while continuing other checks without edit sync" do
    with_client do |client|
      checks = [
        Check.new(0, 0, "references.empty", "true"),
        Check.new(0, 0, "hover.type", "Int32"),
      ]
      doc = Document.new("a.cr", "file:///a.cr", "42", checks)
      caps = JSON.parse(%({"referencesProvider":true,"hoverProvider":true}))
      output = IO::Memory.new
      suite = Suite.new(client, caps, [doc], false, output)

      suite.run

      output.to_s.should contain("Unknown method")
      suite.counts.should eq({"unanswered" => 1, "pass" => 1})
      suite.warm.size.should eq(Suite::ROUNDS)
      suite.edit_total.should eq(0)
    end
  end
end
