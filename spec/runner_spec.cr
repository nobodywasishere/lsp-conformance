require "spec"
require "../src/runner"
require "./support/server"

describe Report do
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
  it "isolates a project, sends clean buffers, and removes the temporary workspace" do
    File.tempfile("session") do |log|
      file = Fixture.new("fixtures/projects/shop/models/a.cr", "42\n# @0 hover.type: Int32")
      report = Report.new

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
