require "spec"
require "../src/runner"
require "./support/server"

describe CompilerSuite do
  it "recompiles a required file after editing and undoing it without modifying the fixture" do
    project = Project.load_all.find!(&.name.==("dependency"))
    source = project.files.find!(&.edit)
    original = File.read(source.path)
    output = IO::Memory.new
    report = Report.new(verbose: true)
    Runner.run("crystal", ["crystal"], project, report, output)
    report.print(output)

    File.read(source.path).should eq(original)
    output.to_s.should contain("after.hover.type → String: pass")
    output.to_s.should contain("undo.hover.type → Int32: pass")
    output.to_s.should contain("| crystal/dependency | 2 | 0 | 0 | 0 | 0 |")
    output.to_s.should_not contain("Warm pass")
    output.to_s.should_not contain("Correct within budget")
  end

  it "keeps unsupported assertions out of the tested denominator and combines with server reports" do
    checks = [
      Check.new(0, 0, "hover.documentation", "test"),
      Check.new(0, 0, "implementation", "type"),
      Check.new(0, 0, "completion.includes", "test"),
      Check.new(0, 0, "publishDiagnostics", "error"),
      Check.new(0, 0, "diagnostic.related", "other -> error"),
    ]
    doc = Document.new("a.cr", "file:///a.cr", "test", checks)
    suite = CompilerSuite.new(CompilerTools.new(["not-invoked"], Dir.current), [doc], false)
    suite.run
    suite.counts.should eq({"unsupported" => 5})

    report = Report.new
    report.add("crystal", suite)
    with_client do |client|
      server = Suite.new(client, JSON.parse("{}"), [] of Document, false)
      server.features["hover"]["pass"] = 1
      report.add("server", server, 1.0, 0, 0)
    end
    output = IO::Memory.new
    report.print(output)
    output.to_s.should contain("| textDocument/hover | 1 unsupported | 1/1 |")
    output.to_s.should contain("| crystal | 0 | 0 | 0 | 5 | - | - | - | - |")
    output.to_s.should contain("Warm pass")
    output.to_s.should_not contain("| crystal | 0/0 |")
  end
end
