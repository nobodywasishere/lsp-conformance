require "spec"
require "../src/runner"
require "./support/server"

describe SemanticEdit do
  it "uses UTF-16 for both the start and changing width of an incremental edit" do
    file = Fixture.new("a.cr", "😀 = \"💎\"\n#   ^ edit: 42")
    edit = file.edit || raise "Missing edit"
    forward = edit.change(file.text, incremental: true, restore: false)
    reverse = edit.change(file.text, incremental: true, restore: true)

    start = {line: 0, character: 5}
    replace_string = {start: start, end: {line: 0, character: 9}}
    replace_number = {start: start, end: {line: 0, character: 7}}

    forward.should eq({range: replace_string, text: "42"})
    reverse.should eq({range: replace_number, text: "\"💎\""})
  end

  it "preserves other lines, CRLF and the final newline state for full sync" do
    text = "x = 42\r\ny = 42\r\nputs y"
    edit = SemanticEdit.new(1, 4, "42", "\"test\"")

    edit.change(text, false, false).should eq({text: "x = 42\r\ny = \"test\"\r\nputs y"})
    edit.change(text, false, true).should eq({text: text})
  end

  it "allows deletion and end-of-line insertion" do
    deletion = SemanticEdit.new(0, 0, "abc", "")
    insertion = SemanticEdit.new(0, 3, "", "def")

    deletion.change("abc\n", false, false).should eq({text: "\n"})
    insertion.change("abc", false, false).should eq({text: "abcdef"})
  end

  it "rejects unchanged edits and unpaired expectations before launch" do
    expect_raises(Exception, /must change/) do
      Fixture.new("a.cr", "42\n# @0 edit: 42")
    end

    examples = [
      "x = 1\n#   ^ edit: 2\nputs x\n#    ^ hover.type: Int32",
      "puts x\n#    ^ hover.type: Int32\n#    ^ after.hover.type: String",
      "x = 1\n#   ^ edit: 2\nputs x\n#    ^ hover.type: Int32\n#    ^ after.hover.type: Int32",
      "x = 1\n#   ^ edit: 2\nputs x\n#    ^ hover.type: Int32\n#    ^ after.definition.empty: true",
    ]

    examples.each do |source|
      file = Fixture.new("a.cr", source)

      expect_raises(Exception, /a.cr/) do
        Project.new("", [file]).validate
      end
    end
  end

  it "rejects queries and labels whose coordinates are replaced" do
    sources = [
      "x = 1\n# @0 edit: 2\n# @0 hover.type: Int32\n# @0 after.hover.type: String",
      "x = 1\n# @0 label: x\n# @0 edit: 2\nputs x\n#    ^ hover.type: Int32\n#    ^ after.hover.type: String",
    ]

    sources.each do |source|
      file = Fixture.new("a.cr", source)

      expect_raises(Exception, /outside the edited suffix/) do
        Project.new("", [file]).validate
      end
    end
  end
end

describe Freshness do
  it "reports equal first and correct latencies for an immediate hit" do
    sample = Freshness.new("a.cr")
    start = Time.instant

    sample.measure(start, 1.second, Time::Span.zero) do
      {"pass", start + 2.milliseconds}
    end

    sample.attempts.should eq(1)
    sample.first_ms.should eq(2.0)
    sample.correct_ms.should eq(2.0)
  end

  it "preserves the first miss when an intermediate answer is stale" do
    sample = Freshness.new("a.cr")
    start = Time.instant
    statuses = ["missing", "stale", "pass"]

    sample.measure(start, 1.second, Time::Span.zero) do
      {statuses.shift, start + sample.attempts.milliseconds}
    end

    sample.first_status.should eq("missing")
    sample.first_ms.should eq(1.0)
    sample.correct_ms.should eq(3.0)
  end

  it "rejects responses after the deadline and handles RPC timeouts" do
    sample = Freshness.new("a.cr")
    start = Time.instant

    sample.measure(start, 1.second, Time::Span.zero) do
      {"pass", start + 2.seconds}
    end

    sample.first_status.should eq("timeout")
    sample.first_ms.should be_nil
    sample.correct_ms.should be_nil

    timeout = Freshness.new("b.cr")
    timeout.measure(Time.instant, 1.second, Time::Span.zero) do
      raise Client::RequestTimeout.new("no response")
    end

    timeout.attempts.should eq(1)
    timeout.correct_ms.should be_nil
  end

  it "retains the first stale response when a retry times out" do
    sample = Freshness.new("a.cr")
    start = Time.instant

    sample.measure(start, 1.second, Time::Span.zero) do
      if sample.attempts > 1
        raise Client::RequestTimeout.new("retry timed out")
      end

      {"stale", start + 4.milliseconds}
    end

    sample.first_status.should eq("stale")
    sample.first_ms.should eq(4.0)
    sample.correct_ms.should be_nil
    sample.attempts.should eq(2)
  end

  it "detects stale responses after a cross-file change and its undo" do
    File.tempfile("messages") do |log|
      source = Fixture.new("fixtures/projects/test/value.cr", "x = 42\n#   ^ edit: \"updated\"")
      query = Fixture.new("fixtures/projects/test/main.cr", "puts x\n#    ^ hover.type: Int32\n#    ^ after.hover.type: String")
      project = Project.new("test", [query, source])
      project.validate

      report = Report.new(verbose: true)
      Runner.run("mock", TestServer.command(log.path), project, report, IO::Memory.new)
      output = IO::Memory.new
      report.print(output)

      output.to_s.lines.count(&.includes?("| stale |")).should eq(2)
      output.to_s.should contain("| 2/2 | 2/2 | 100.0% | 0 |")

      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      edits = messages.select { |message| message["method"]? == "textDocument/didChange" }
      forward, undo = edits.last(2).map(&.["params"])
      forward["textDocument"]["uri"].as_s.should end_with("/value.cr")
      forward["textDocument"]["version"].should eq(2)
      undo["textDocument"]["version"].should eq(3)
      undo["contentChanges"][0]["text"].should eq("42")
    end
  end

  it "keeps unsupported and unverifiable baselines out of the stale rate" do
    with_client do |client|
      before = Check.new(1, 0, "hover.type", "Bool")
      target = Check.new(1, 0, "hover.type", "String")
      edit = SemanticEdit.new(0, 0, "1", "2")
      doc = Document.new("a.cr", "file:///a.cr", "1\nx", [before],
        edit: edit, after_checks: [target])

      caps = client.initialize_server(Dir.current)
      suite = Suite.new(client, caps, [doc], false, IO::Memory.new)
      suite.run
      suite.freshness.first.first_status.should eq("baseline failed")

      unsupported = Suite.new(client, JSON.parse("{}"), [doc], false, IO::Memory.new)
      unsupported.run
      unsupported.freshness.first.first_status.should eq("unsupported")

      report = Report.new
      report.add("mock", suite, 1.0, 0, 0)
      output = IO::Memory.new
      report.print(output)
      output.to_s.should contain("| 0/0 | 0/0 | - | 1 |")
    end
  end
end
