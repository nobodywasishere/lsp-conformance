require "spec"
require "../src/behavior_run"
require "./support/server"

private def behavior(mode : String, &)
  File.tempfile("behavior-log") do |log|
    command = TestServer.command(log.path)
    command.insert(1, "BEHAVIOR_TEST=#{mode}")
    run = BehaviorRun.new(command, 5.milliseconds)
    run.exercise
    messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
    yield run, messages
  ensure
    log.delete
  end
end

describe BehaviorSession do
  it "waits for progress without cancelling it and bounds unfinished work" do
    %w[progress-end progress-stalled].each do |mode|
      File.tempfile("observed") do |log|
        command = TestServer.command(log.path)
        command.insert(1, "BEHAVIOR_TEST=#{mode}")
        client = Client.new(command, Dir.current)
        begin
          session = BehaviorSession.new(client, Dir.current, {} of String => Document)
          expected = mode == "progress-end" ? "settled" : "progress-timeout"
          session.settle(50.milliseconds, 300.milliseconds).should eq(expected)
        ensure
          client.close
        end

        messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
        messages.first["params"]["capabilities"]["window"]["workDoneProgress"].as_bool.should be_true
        messages.find! { |msg| msg["id"]? == "work" }["result"].raw.should be_nil
        messages.none? { |msg| msg["method"]? == WorkProgress::CANCEL }.should be_true
      ensure
        log.delete
      end
    end
  end

  it "drains queued notifications and acknowledges progress even with zero delay" do
    File.tempfile("queued-progress") do |log|
      command = TestServer.command(log.path)
      command.insert(1, "BEHAVIOR_TEST=progress-queued")
      client = Client.new(command, Dir.current)
      begin
        session = BehaviorSession.new(client, Dir.current, {} of String => Document)
        # Give the reader a queued notification ahead of the progress request.
        sleep 50.milliseconds
        session.settle(Time::Span.zero, 150.milliseconds).should eq("progress-timeout")
        messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
        messages.find! { |msg| msg["id"]? == "work" }["result"].raw.should be_nil
      ensure
        client.close
      end
    ensure
      log.delete
    end
  end

  it "gates queries and changes when the server does not accept open documents" do
    behavior("closed") do |run, messages|
      messages.compact_map(&.["method"]?.try(&.as_s)).should eq(%w[initialize initialized shutdown exit])
      run.results["opening/hover"].should eq("unsupported")
      run.results["changes"].should eq("unsupported")
      run.timings.should be_empty
    end
  end

  it "uses the negotiated change kind and replays identical text in an independent workspace" do
    %w[full incremental].each do |mode|
      behavior(mode) do |run, messages|
        roots = messages.select { |message| message["method"]? == "initialize" }.map(&.["params"]["rootUri"].as_s)
        roots.uniq.size.should eq(2)
        roots.each { |uri| Dir.exists?(URI.parse(uri).path).should be_false }
        opened = messages.select { |message| message["method"]? == "textDocument/didOpen" }.map(&.["params"]["textDocument"])
        changes = messages.select { |message| message["method"]? == "textDocument/didChange" }.map(&.["params"])
        changes.each do |params|
          params["contentChanges"][0].as_h.has_key?("range").should eq(mode == "incremental")
        end

        first, fresh = opened.select { |doc| doc["uri"].as_s.ends_with?("/specialization.cr") }
        updates = changes.select { |params| params["textDocument"]["uri"] == first["uri"] }
        updates.map(&.["textDocument"]["version"].as_i).should eq([2, 3])
        fresh["text"].as_s.should contain("IndexSlot(String)")
        run.results["edited/specialization"].should eq("pass")
        run.results["undo/specialization"].should eq("pass")
        run.results["history/specialization"].should eq("pass")
      end
    end
  end
end

describe BehaviorRun do
  it "reports completed and timed out probes before retiring a blocked callback pipe" do
    command = TestServer.command
    command.insert(1, "BEHAVIOR_TEST=blocked-callback")
    output = IO::Memory.new
    expect_raises(Client::RequestTimeout) do
      BehaviorRun.run("blocked", command, false, Time::Span.zero, output)
    end

    rows = output.to_s.lines
    rows.size.should eq(8)
    rows.first.should match(/opening\/block_return: wrong .*ms/)
    rows.skip(1).all?(&.ends_with?(": timeout")).should be_true
  end

  it "keeps opening misses separate from identical replay queries" do
    behavior("slow") do |run, messages|
      run.results["opening/specialization"].should eq("missing")
      run.results["replay/specialization"].should eq("pass")
      run.timings["opening/specialization"].should be >= 0
      asks = messages.select { |message| message["method"]? == "textDocument/hover" && message["params"]["textDocument"]["uri"].as_s.ends_with?("/specialization.cr") }
      asks[0]["params"].should eq(asks[1]["params"])
    end
  end

  it "distinguishes a history-dependent answer from an incorrect baseline" do
    behavior("stale") do |run, _|
      run.results["history/specialization"].should eq("edited-only-miss")
      run.results["history/block_return"].should eq("unobserved")
      run.results["history/insert_local"].should eq("both-missed")
    end
  end

  it "detects a cursor-dependent miss but still follows a verified definition back to its uses" do
    behavior("unstable") do |run, _|
      run.results["navigation/consistency"].should eq("inconsistent")
      run.results["navigation/round-trip"].should eq("pass")
      run.results["equivalent/consistency"].should eq("pass")
    end
  end

  it "rejects a reference that leaks into an independent scope" do
    behavior("leak") do |run, _|
      run.results["navigation/exclude-shadow"].should eq("wrong")
      run.results["navigation/round-trip"].should eq("wrong")
    end
  end

  it "applies the accepted rename, queries past the old identifier and shifts by a comment" do
    behavior("full") do |run, messages|
      run.results["rename"].should eq("pass")
      run.results["renamed/definition"].should eq("pass")
      run.results["comment/definition"].should eq("pass")
      edits = messages.select { |message| message["method"]? == "textDocument/didChange" && message["params"]["textDocument"]["uri"].as_s.ends_with?("/behavior.cr") }
      first, shifted = edits.map(&.["params"]["contentChanges"][0]["text"].as_s)
      first.should contain("puts credit_total")
      first.should contain("puts amount")
      shifted.should eq("# 💎\n" + first)
      target = messages.reverse_each.find! { |message| message["method"]? == "textDocument/definition" }
      target["params"]["position"]["character"].as_i.should eq("puts credit_total".size - 1)
    end
  end

  it "never applies a partial rename and still runs the independent comment check" do
    behavior("partial") do |run, _|
      run.results["rename"].should eq("wrong")
      run.results.has_key?("renamed/definition").should be_false
      run.results["comment/definition"].should eq("pass")
    end
  end
end
