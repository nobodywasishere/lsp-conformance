require "spec"
require "../src/runner"
require "./support/server"

describe QuickFixes do
  it "requests a quick fix with the server diagnostic and resolves the returned opaque data" do
    with_client do |client|
      path = "fixtures/projects/quick_fix/main.cr"
      file = Fixture.new(path, File.read(path))
      doc = Document.new(path, "file:///main.cr", file.text, file.checks)
      caps = JSON.parse(%({"diagnosticProvider":{},"codeActionProvider":{"resolveProvider":true}}))
      suite = Suite.new(client, caps, [doc], true, nil)
      suite.run
      suite.counts.should eq({"pass" => 1})
      suite.warm_total.should eq(0)
      doc.current_text.should eq(file.text)
    end
  end

  it "distinguishes unavailable diagnostic context from a missing fix and gates action kinds" do
    with_client do |client|
      check = Check.new(0, 0, "codeAction.fix", "puts greeting")
      doc = Document.new("main.cr", "file:///main.cr", "puts greting", [check])
      caps = JSON.parse(%({"codeActionProvider":true}))
      suite = Suite.new(client, caps, [doc], false, nil)
      suite.run(check_only: true)
      suite.counts.should eq({"unobserved" => 1})
      other = JSON.parse(%({"codeActionProvider":{"codeActionKinds":["refactor"]}}))
      Protocol.supported?(other, "codeAction").should be_false
      Matcher.judge(check, JSON.parse("[]"), [doc]).should eq("missing")
    end
  end

  it "compares enabled edits without depending on titles, list order or workspace edit encoding" do
    check = Check.new(0, 0, "codeAction.fix", "puts greeting")
    doc = Document.new("main.cr", "file:///main.cr", "puts greting", [check])
    range = {start: {line: 0, character: 5}, end: {line: 0, character: 12}}
    edits = [{range: range, newText: "greeting"}]
    change = {textDocument: {uri: doc.uri, version: 1}, edits: edits}
    fix = {title: "Corriger", edit: {documentChanges: [change]}}
    wrong = {title: "Fix", edit: {changes: {doc.uri => edits, "file:///other" => edits}}}
    command = {title: "Fix", command: "external.command"}
    disabled = fix.merge(disabled: {reason: "Unavailable"})
    Matcher.judge(check, JSON.parse([wrong, fix].to_json), [doc]).should eq("pass")
    Matcher.judge(check, JSON.parse([wrong].to_json), [doc]).should eq("wrong")
    Matcher.judge(check, JSON.parse([command].to_json), [doc]).should eq("unobserved")
    Matcher.judge(check, JSON.parse([disabled].to_json), [doc]).should eq("missing")
  end
end
