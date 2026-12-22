require "spec"
require "../src/runner"
require "./support/server"

private PUSH = %({"textDocumentSync":{"openClose":true,"change":2}})

private def run_checks(caps : String, uri : String, checks : Array(Check), after : Array(Check) = [] of Check, edit : SemanticEdit? = nil) : Suite
  suite = nil
  with_client do |client|
    doc = Document.new("a.cr", uri, "42\n42", checks, edit: edit, after_checks: after)
    suite = Suite.new(client, JSON.parse(caps), [doc], false, nil, 700.milliseconds)
    suite.run(check_only: true)
  end
  suite.as(Suite)
end

describe DocumentProblems do
  it "accepts pushed errors, their repair and undo without a pull provider" do
    before = Check.new(0, 0, "diagnostic", "error")
    after = Check.new(0, 0, "diagnostic.noErrors", "true")
    suite = run_checks(PUSH, "file:///push.cr", [before], [after], SemanticEdit.new(0, 0, "42", "43"))
    suite.counts.should eq({"pass" => 1})
    suite.freshness.map(&.first_status).should eq(["pass", "pass"])
    suite.warm.should be_empty
  end

  it "reuses one publication for several checks on the same document" do
    checks = [Check.new(0, 0, "diagnostic", "error"), Check.new(0, 0, "diagnostic", "warning"), Check.new(1, 0, "diagnostic", "error")]
    suite = run_checks(PUSH, "file:///push.cr", checks)
    suite.outcomes.map(&.[:status]).should eq(%w[pass wrong wrong])
  end

  it "adds pushed problems that a pull report omits" do
    pull = %({"diagnosticProvider":{},"textDocumentSync":2})
    run_checks(pull, "file:///push.cr", [Check.new(0, 0, "diagnostic", "error")]).counts.should eq({"pass" => 1})
    run_checks(pull, "file:///push.cr", [Check.new(0, 0, "diagnostic.empty", "true")]).counts.should eq({"wrong" => 1})
  end

  it "waits for the analysis behind an early empty report" do
    run_checks(PUSH, "file:///settling.cr", [Check.new(0, 0, "diagnostic", "error")]).counts.should eq({"pass" => 1})
    run_checks(PUSH, "file:///settling.cr", [Check.new(0, 0, "diagnostic.noErrors", "true")]).counts.should eq({"wrong" => 1})
  end

  it "counts silence only against a server that publishes elsewhere" do
    check = Check.new(0, 0, "diagnostic", "error")
    clean = Check.new(0, 0, "diagnostic.noErrors", "true")
    run_checks(PUSH, "file:///silent.cr", [check]).counts.should eq({"unobserved" => 1})
    run_checks("{}", "file:///silent.cr", [check]).counts.should eq({"unsupported" => 1})

    with_client do |client|
      docs = [Document.new("push.cr", "file:///push.cr", "42", [check]), Document.new("silent.cr", "file:///silent.cr", "42", [check, clean])]
      suite = Suite.new(client, JSON.parse(PUSH), docs, false, nil, 700.milliseconds)
      suite.run(check_only: true)
      suite.outcomes.map(&.[:status]).should eq(%w[pass missing unobserved])
    end
  end

  it "stops waiting the full limit for a server that never publishes" do
    with_client do |client|
      limit = 1.second
      problems = DocumentProblems.new(client, JSON.parse(PUSH), DocumentDiagnostics.new, limit)
      doc = Document.new("a.cr", "file:///silent.cr", "42", [] of Check)
      waits = (0..3).map do
        start = Time.instant
        problems.await(doc, Check.new(0, 0, "diagnostic", "error")) { "pass" }.should eq("unobserved")
        Time.instant - start
      end

      waits.first(3).all?(&.>=(limit)).should be_true
      waits.last.should be < limit
    end
  end

  it "ignores publications for an older version and those discarded by an edit" do
    with_client do |client|
      client.notify("textDocument/didOpen", {textDocument: {uri: "file:///push.cr", version: 1, text: ""}})
      client.publication("file:///push.cr", 1, 1.second)
      client.latest_publication("file:///push.cr", 1).should_not be_nil
      client.latest_publication("file:///push.cr", 2).should be_nil
      client.discard_publication("file:///push.cr")
      client.latest_publication("file:///push.cr", 1).should be_nil
      client.publishes?.should be_true
    end
  end
end
