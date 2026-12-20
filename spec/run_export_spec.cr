require "spec"
require "../src/runner"
require "./support/server"

describe RunExport do
  it "records every marker including unsupported ones, with edit evidence and server identity" do
    export = RunExport.new
    export.server("mock", ["mock", "--stdio"], "/usr/bin/env")
    with_client do |client|
      checks = [Check.new(0, 0, "hover.type", "Int32"), Check.new(0, 0, "definition.empty", "true")]
      doc = Document.new("a.cr", "file:///a", "1", checks)
      suite = Suite.new(client, JSON.parse(%({"hoverProvider":true})), [doc], false, nil)
      suite.run(check_only: true)
      suite.freshness << Freshness.new("a.cr:1 hover", "unobserved")
      export.session("mock", "shop", JSON.parse(%({"name":"mock","version":"2"})), suite, 1.0, 42, 35)
    end

    path = File.tempname
    begin
      export.write(path, false)
      data = JSON.parse(File.read(path))
      data["environment"]["crystal"].should eq(Crystal::VERSION)
      data["servers"]["mock"]["command"].should eq(["mock", "--stdio"])
      data["servers"]["mock"]["sha256"].should eq(Digest::SHA256.hexdigest(File.read("/usr/bin/env")))
      session = data["sessions"][0]
      session["server_info"]["version"].should eq("2")
      session["workspace"].should eq("shop")
      session["assertions"].as_a.map(&.["status"].as_s).should eq(["pass", "unsupported"])
      session["assertions"][0]["line"].should eq(0)
      session["assertions"][0]["expected"].should eq("Int32")
      session["edits"][0]["first_status"].should eq("unobserved")
      session["edits"][0]["correct_ms"].raw.should be_nil
    ensure
      File.delete?(path)
    end
  end

  it "labels tree memory in both output formats" do
    export = RunExport.new(tree_rss: true)
    report = Report.new(check_only: true, tree_rss: true)
    project = Project.new("", [Fixture.new("local.cr", "42\n# @0 hover.type: Int32")])
    Runner.run("mock", TestServer.command, project, report, export: export)
    output = IO::Memory.new
    report.print(output)
    output.to_s.should contain("Peak tree RSS MiB")

    path = File.tempname
    begin
      export.write(path, false)
      data = JSON.parse(File.read(path))
      data["environment"]["tree_rss"].as_bool.should be_true
      session = data["sessions"][0]
      session["peak_tree_rss_kib"].as_i.should be > 0
      session["peak_server_rss_kib"]?.should be_nil
    ensure
      File.delete?(path)
    end
  end

  it "distinguishes a missing executable from failed sessions and preserves existing exports" do
    export = RunExport.new
    export.server("absent", ["missing"], nil)
    path = File.tempname
    begin
      export.write(path, true)
      expect_raises(File::AlreadyExistsError) { export.write(path, false) }
      data = JSON.parse(File.read(path))
      data["failed"].as_bool.should be_true
      data["servers"]["absent"]["sha256"].raw.should be_nil
      data["sessions"].as_a.should be_empty
    ensure
      File.delete?(path)
    end
  end
end
