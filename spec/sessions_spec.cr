require "spec"
require "../src/sessions"
require "./support/server"

private def project(name : String, line : Int32 = 0) : Project
  marker = "42\n" * (line + 1) + "# @0 hover.type: Int32"
  Project.new(name, [Fixture.new("#{name}.cr", marker)], standalone: true)
end

describe Sessions do
  it "runs every project once and keeps each session's details together" do
    names = %w[a b c d e]
    export = RunExport.new
    report = Report.new(verbose: true, check_only: true)
    output = IO::Memory.new
    sessions = Sessions.new("mock", TestServer.command, names.map { |name| project(name) }, report, nil, export, output)
    sessions.run(3).should be_true

    output.to_s.lines.count(&.includes?("hover.type")).should eq(5)
    path = File.tempname
    begin
      export.write(path, false)
      data = JSON.parse(File.read(path))
      data["sessions"].as_a.map(&.["workspace"].as_s).should eq(names)
      data["sessions"][0]["assertions"][0]["first"].should eq("pass")
    ensure
      File.delete?(path)
    end

    table = IO::Memory.new
    report.print(table)
    table.to_s.should contain("| mock | 5 | 0 | 0 | 0 |")
  end

  it "reports a failed session and completes the others" do
    projects = [project("a"), project("broken", TestServer::CRASH_LINE), project("c")]
    errors = IO::Memory.new
    report = Report.new(check_only: true)
    Sessions.new("mock", TestServer.command, projects, report, output: IO::Memory.new, errors: errors).run(2).should be_false
    errors.to_s.should start_with("mock broken: ")
    errors.to_s.lines.size.should eq(1)

    table = IO::Memory.new
    report.print(table)
    table.to_s.should contain("| mock | 2 | 0 | 0 | 0 | 1 |")
  end
end
