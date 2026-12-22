require "spec"
require "../src/compliance_run"
require "./support/server"

private def results(fault : String) : Hash(String, String)
  root = File.tempname("compliance-spec")
  Dir.mkdir(root)
  command = TestServer.command
  command.insert(1, "COMPLIANCE_TEST=#{fault}")
  run = ComplianceRun.new(command, root, limit: 1.second)
  run.exercise
  run.results
ensure
  root.try { |path| FileUtils.rm_rf(path) }
end

private def failures(fault : String) : Hash(String, String)
  results(fault).reject { |_, status| status == "pass" }
end

describe ComplianceRun do
  it "passes a server that follows every rule, with either kind of synchronization" do
    results("none").keys.sort!.should eq(ComplianceRun::CHECKS.sort)
    failures("none").should be_empty
    failures("full").should be_empty
  end

  {
    "early"    => "request before initialize",
    "twice"    => "second initialize",
    "encoding" => "position encoding",
    "unknown"  => "unknown request",
    "params"   => "missing parameters",
    "units"    => "ordered UTF-16 changes",
    "links"    => "undeclared location links",
    "nested"   => "undeclared nested symbols",
    "offsets"  => "undeclared label offsets",
    "reply"    => "shutdown reply",
    "late"     => "request after shutdown",
    "code"     => "exit after shutdown",
    "exit"     => "exit without shutdown",
  }.each do |fault, check|
    it "reports a wrong #{check}" do
      failures(fault).should eq({check => "wrong"})
    end
  end

  it "distinguishes a lost reply, a lost connection and absent evidence" do
    failures("id").should eq({"string request ID" => "unanswered"})
    failures("empty").should eq({"undeclared nested symbols" => "unobserved"})
    failures("bare").should eq({"ordered UTF-16 changes" => "unsupported", "undeclared location links" => "unsupported"})

    lost = failures("notification")
    lost["unknown notification"].should eq("disconnected")
    lost["shutdown reply"].should eq("unanswered")
    lost.has_key?("request before initialize").should be_false
  end

  it "counts only tested checks and leaves a server that never starts unanswered" do
    output = IO::Memory.new
    ComplianceRun.run("broken", ["/usr/bin/true"], output: output)
    output.to_s.should contain("broken request before initialize: disconnected")
    output.to_s.should contain("broken exit without shutdown: unanswered")
    output.to_s.should end_with("broken compliance: 0/#{ComplianceRun::CHECKS.size}\n")
  end
end
