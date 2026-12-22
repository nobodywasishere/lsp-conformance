require "spec"
require "../src/runner"
require "./support/server"

describe Report do
  it "excludes inconclusive evidence from denominators while keeping it visible in totals" do
    with_client do |client|
      suite = Suite.new(client, JSON.parse("{}"), [] of Document, false)
      suite.counts["unobserved"] = 1
      suite.features["publishDiagnostics"]["unobserved"] = 1
      report = Report.new(check_only: true)
      report.add("one", suite, 1.0, 0, 0)
      output = IO::Memory.new
      report.print(output)
      output.to_s.should contain("| Unsupported | Unobserved | Init ms |")
      output.to_s.should contain("| one | 0 | 0 | 0 | 0 | 1 | 1.0 |")
      output.to_s.should contain("| textDocument/publishDiagnostics | 1 unobserved |")
    end
  end

  it "shows one method row across workspaces with separate denominators for each server" do
    with_client do |client|
      report = Report.new(verbose: true, check_only: true)
      checks = [Check.new(0, 0, "hover.type", "Int32"), Check.new(0, 0, "definition.empty", "true")]
      doc = Document.new("a.cr", "file:///a", "1", checks)
      caps = JSON.parse(%({"hoverProvider":true}))
      suite = Suite.new(client, caps, [doc], false, nil)
      suite.run(check_only: true)
      report.add("one", suite, 1.0, 0, 0)
      report.add("one", suite, 1.0, 0, 0, "second")

      other = Suite.new(client, JSON.parse("{}"), [doc], false, nil)
      other.run(check_only: true)
      report.add("two", other, 1.0, 0, 0)
      output = IO::Memory.new
      report.print(output)
      output.to_s.should contain("| Method (pass/tested) | one | two |")
      output.to_s.should contain("| textDocument/hover | 2/2 | 1 unsupported |")
      output.to_s.should contain("| textDocument/definition | 2 unsupported | 1 unsupported |")
      output.to_s.should contain("| one/second | 1 | 0 | 0 | 1 |")
      output.to_s.should contain("| Solved / accuracy | one | two |")
      output.to_s.should contain("| Types | 100.0% / 100.0% | 0.0% / - |")
      output.to_s.should contain("| **Average** | **50.0%** | **0.0%** |\n| Editor extras | - / - | - / - |")
    end
  end

  it "counts attempted edits with inconclusive first replies even when a retry succeeds" do
    with_client do |client|
      suite = Suite.new(client, JSON.parse("{}"), [] of Document, true)
      suite.freshness << Freshness.new("skipped.cr", "unobserved")

      recovered = Freshness.new("recovered.cr")
      recovered.measure(Time.instant, 1.second, 1.millisecond) do
        {recovered.attempts == 1 ? "unobserved" : "pass", Time.instant}
      end
      suite.freshness << recovered

      inconclusive = Freshness.new("inconclusive.cr")
      inconclusive.measure(Time.instant, 1.second, 1.second) do
        {"unobserved", Time.instant}
      end
      suite.freshness << inconclusive

      report = Report.new
      report.add("test", suite, 1.0, 0, 0)
      output = IO::Memory.new
      report.print(output)
      output.to_s.should contain("| test | 1/2 | 0/2 | 0.0% | 1 |")
    end
  end

  it "computes freshness rates from all responses and omits unobserved latencies" do
    with_client do |client|
      suite = Suite.new(client, JSON.parse("{}"), [] of Document, true)
      report = Report.new

      ["pass", "pass", "stale"].each_with_index do |status, index|
        sample = Freshness.new("a.cr")
        start = Time.instant

        sample.measure(start, 1.second, 1.second) do
          {status, start + (index + 1).milliseconds}
        end

        suite.freshness << sample
      end

      report.add("test", suite, 1.0, 0, 0)
      suite.freshness.clear
      suite.freshness << Freshness.new("b.cr", "timeout")
      suite.freshness << Freshness.new("c.cr", "unsupported")
      report.add("test", suite, 1.0, 0, 0, "shop")

      output = IO::Memory.new
      report.print(output)
      output.to_s.should contain("| test | 2/4 | 1/3 | 33.3% | 1 | 2.0 | 1.0 |")
    end
  end

  it "pools samples across workspaces and keeps servers separate by default" do
    with_client do |client|
      first = Suite.new(client, JSON.parse("{}"), [] of Document, false)
      first.counts["pass"] = 2
      first.warm.concat([1.0, 2.0, 3.0])
      first.warm_total = 5
      first.freshness << Freshness.new("a.cr", "unsupported")

      second = Suite.new(client, JSON.parse("{}"), [] of Document, true)
      second.counts["pass"] = 1
      second.counts["wrong"] = 1
      second.warm << 100.0
      second.warm_total = 1
      second.freshness << Freshness.new("b.cr", "baseline failed")

      report = Report.new
      report.add("one", first, 5.0, 4096, 1024)
      report.add("one", second, 8.0, 3072, 2048, "shop")
      report.add("two", second, 8.0, 3072, 2048, "shop")

      output = IO::Memory.new
      report.print(output)
      tables = output.to_s

      tables.should contain("| one | 3 | 1 | 0 | 0 | 5.0 | - | 4.0 | 1.0 |")
      tables.should contain("| one | 4/6 | 2.0 | 100.0 | 100.0 |")
      tables.should contain("| one | 0/0 | 0/0 | - | 2 |")
      tables.should contain("| two | 1 | 1 | 0 | 0 |")
      tables.should_not contain("shop")
      tables.should_not contain("Semantic edit")
    end
  end

  it "shows each session and individual semantic edits in verbose mode" do
    with_client do |client|
      suite = Suite.new(client, JSON.parse("{}"), [] of Document, true)
      suite.freshness << Freshness.new("item.cr:1", "unsupported")

      report = Report.new(verbose: true)
      report.add("one", suite, 1.0, 0, 0)
      report.add("one", suite, 2.0, 0, 0, "shop")

      output = IO::Memory.new
      report.print(output)

      output.to_s.should contain("| one | item.cr:1 | unsupported |")
      output.to_s.should contain("| one/shop | item.cr:1 | unsupported |")
    end
  end

  it "renders unavailable timings, memory units and separate rows for each session" do
    with_client do |client|
      report = Report.new
      report.empty?.should be_true

      suite = Suite.new(client, JSON.parse("{}"), [] of Document, false)
      report.add("first", suite, 1.25, 2048, 1024)
      report.add("second", suite, 2.0, 0, 0)
      report.empty?.should be_false

      output = IO::Memory.new
      report.print(output)
      tables = output.to_s

      tables.should contain("| - | 2.0 | 1.0 |")
      tables.should contain("| second | 0 | 0 | 0 | 0 | 2.0 | - | - | - |")
      tables.should contain("| first | 0/0 | - | - | - | 0/0 | - | - | - |")
      tables.lines.count(&.starts_with?("| Server |")).should eq(2)
    end
  end
end

describe Runner do
  it "copies the manifest before initialization and only opens Crystal files" do
    project = Project.load_all.find { |item| item.name == "single_target" }
    project = project || raise "Missing single_target fixture"
    project.support_files.should eq(["fixtures/projects/single_target/shard.yml"])

    File.tempfile("session") do |session|
      logs = IO::Memory.new
      output = IO::Memory.new
      command = TestServer.command(session.path)

      Runner.run("mock", command, project, Report.new, output, server_logs: logs)

      logs.to_s.should contain("[mock] name: catalog\n")
      logs.to_s.should contain("[mock]     main: src/main.cr\n")
      output.to_s.should be_empty

      messages = File.read_lines(session.path).map { |line| JSON.parse(line) }
      opened = messages.select { |message| message["method"]? == "textDocument/didOpen" }
      opened.size.should eq(2)

      opened.each do |message|
        message["params"]["textDocument"]["uri"].as_s.should end_with(".cr")
      end
    end
  end

  it "leaves manifest-free fixtures alone and separates logs from verbose output" do
    project = Project.new("", [Fixture.new("local.cr", "42\n# @0 hover.type: Int32")])
    logs = IO::Memory.new
    output = IO::Memory.new

    Runner.run("mock", TestServer.command, project, Report.new(verbose: true), output, logs)

    logs.to_s.should eq("[mock] shard.yml not found\n")
    output.to_s.should contain("hover.type")
    output.to_s.should_not contain("shard.yml")
  end

  it "scores every marker of a session that never starts" do
    project = Project.new("", [Fixture.new("local.cr", "42\n# @0 hover.type: Int32\n# @0 references.empty: true")])
    report = Report.new(check_only: true)
    failure = Runner.run("broken", ["/usr/bin/true"], project, report, IO::Memory.new)
    failure.to_s.should start_with("Failed to initialize: Connection lost")

    healthy = Runner.run("mock", TestServer.command, project, report, IO::Memory.new)
    healthy.should be_nil

    output = IO::Memory.new
    report.print(output)
    output.to_s.should contain("| Unsupported | Unanswered | Init ms |")
    output.to_s.should contain("| broken | 0 | 0 | 0 | 0 | 2 | - | - |")
    output.to_s.should contain("| textDocument/hover | 0/1, 1 unanswered | 1/1 |")
  end

  it "rejects file paths that escape the temporary workspace" do
    project = Project.new("shop", [] of Fixture)

    expect_raises(Exception, /outside workspace/) do
      project.destination(Dir.current, "fixtures/projects/shop/../outside.yml")
    end
  end

  it "isolates a project, sends clean buffers, and removes the temporary workspace" do
    File.tempfile("session") do |log|
      file = Fixture.new("fixtures/projects/shop/models/a.cr", "42\n# @0 hover.type: Int32")
      report = Report.new(verbose: true)
      project = Project.new("shop", [file])
      Runner.run("test", TestServer.command(log.path), project, report, IO::Memory.new)

      requests = File.read_lines(log.path).map { |line| JSON.parse(line) }
      root = requests.first["params"]["rootPath"].as_s
      documents = requests.select { |request| request["method"]? == "textDocument/didOpen" }
      opened = documents.first["params"]["textDocument"]

      opened["text"].should eq("42\n")
      opened["uri"].should eq(Client.file_uri(File.join(root, "models/a.cr")))
      Dir.exists?(root).should be_false

      edits = requests.select { |request| request["method"]? == "textDocument/didChange" }
      edits.size.should eq(Suite::ROUNDS)
      edits.first["params"]["contentChanges"][0]["text"].should eq("\n")
      edits.last["params"]["contentChanges"][0]["text"].should eq("")

      queries = requests.select { |request| request["method"]? == "textDocument/hover" }
      queries.last(2).map(&.["params"]["position"]["line"].as_i).should eq([1, 0])

      output = IO::Memory.new
      report.print(output)
      output.to_s.should contain("| test/shop | 1 | 0 | 0 | 0 |")
      output.to_s.should contain("| test/shop | 16/16 |")
    end
  end
end
