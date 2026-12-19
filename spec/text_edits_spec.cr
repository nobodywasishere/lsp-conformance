require "spec"
require "../src/benchmark"

private def change_span(first : Int32, last : Int32, replacement : String, line : Int32 = 0) : JSON::Any
  range = {start: {line: line, character: first}, end: {line: line, character: last}}
  JSON.parse({range: range, newText: replacement}.to_json)
end

describe TextEdits do
  it "compares formatted buffers across whole replacements, split edits and different final newlines" do
    doc = Document.new("a", "file:///a", "x=1\n\n", [] of Check)
    whole = change_span(0, 3, "x = 1")
    split = [change_span(1, 1, " "), change_span(2, 2, " ")]
    range = {start: {line: 0, character: 0}, end: {line: 2, character: 0}}
    entire = JSON.parse({range: range, newText: "x = 1\r\n"}.to_json)
    %w[formatting rangeFormatting rangesFormatting].each do |feature|
      check = Check.new(0, 0, feature, "x = 1")
      [[whole], split, [entire]].each do |edits|
        Matcher.judge(check, JSON::Any.new(edits), [doc]).should eq("pass")
      end
      Matcher.judge(check, JSON.parse("[]"), [doc]).should eq("missing")
      Matcher.judge(check, JSON::Any.new([change_span(0, 3, "x = 2")]), [doc]).should eq("wrong")
    end
  end

  it "checks the current file and preserves content outside the requested line after shifts" do
    doc = Document.new("a", "file:///a", "p \"a  b\"\nx=1\n", [] of Check)
    other = Document.new("b", "file:///b", "other", [] of Check)
    doc.change(true)
    check = Check.new(2, 0, "rangeFormatting", "x = 1")
    edit = change_span(0, 3, "x = 1", 2)
    Matcher.judge(check, JSON::Any.new([edit]), [other, doc], doc).should eq("pass")
    extra = change_span(4, 6, " ", 1)
    Matcher.judge(check, JSON::Any.new([edit, extra]), [other, doc], doc).should eq("wrong")
  end

  it "applies UTF-16 spans against original lines, preserving CRLF and insertion order" do
    edits = [
      change_span(0, 1, "next", 1),
      change_span(2, 2, "a"),
      change_span(2, 2, "b"),
      change_span(2, 3, "c"),
    ]
    TextEdits.apply("😀x\r\ny", edits).should eq("😀abc\r\nnext")
    TextEdits.apply("a\n", [change_span(0, 0, "b", 1)]).should eq("a\nb")
  end

  it "rejects overlapping edits, split surrogates, reversed and invalid spans" do
    TextEdits.apply("abc", [change_span(0, 2, ""), change_span(1, 3, "")]).should be_nil
    TextEdits.apply("😀", [change_span(1, 2, "")]).should be_nil
    TextEdits.apply("a", [change_span(1, 0, "")]).should be_nil
    TextEdits.apply("a", [change_span(0, 0, "", 1)]).should be_nil
    TextEdits.apply("a", [change_span(0, 2, "")]).should be_nil
  end

  it "checks rename and quick fix versions against the current buffer" do
    doc = Document.new("a", "file:///a", "x", [] of Check, {"x" => Label.new(0, 0, 1)})
    doc.change(true)
    rename = Check.new(1, 0, "rename", "y -> x")
    fix = Check.new(1, 0, "codeAction.fix", "y")
    edits = [change_span(0, 1, "y", 1)]

    {1 => "wrong", 2 => "pass", 42 => "wrong", nil => "pass", "2" => "wrong"}.each do |version, status|
      change = {textDocument: {uri: doc.uri, version: version}, edits: edits}
      workspace = {documentChanges: [change]}
      TextEdits.rename(rename, JSON.parse(workspace.to_json), [doc]).should eq(status)
      TextEdits.quick_fix(fix, JSON.parse([{edit: workspace}].to_json), doc).should eq(status)
    end
  end

  it "prefers documentChanges even when empty or repeated in changes" do
    doc = Document.new("a", "file:///a", "x", [] of Check, {"x" => Label.new(0, 0, 1)})
    rename = Check.new(0, 0, "rename", "y -> x")
    fix = Check.new(0, 0, "codeAction.fix", "y")
    edits = [change_span(0, 1, "y")]
    change = {textDocument: {uri: doc.uri, version: 1}, edits: edits}
    workspace = {changes: {doc.uri => edits}, documentChanges: [change]}

    TextEdits.rename(rename, JSON.parse(workspace.to_json), [doc]).should eq("pass")
    TextEdits.quick_fix(fix, JSON.parse([{edit: workspace}].to_json), doc).should eq("pass")

    workspace[:documentChanges].clear
    TextEdits.rename(rename, JSON.parse(workspace.to_json), [doc]).should eq("missing")
    TextEdits.quick_fix(fix, JSON.parse([{edit: workspace}].to_json), doc).should eq("wrong")
  end

  it "accepts coalesced edits only when the complete resulting document matches" do
    doc = Document.new("a", "file:///a", "a + a", [] of Check,
      {"first" => Label.new(0, 0, 1), "second" => Label.new(0, 4, 1)})
    check = Check.new(0, 0, "rename", "b -> first, second")
    doc.change(true)

    ["b + b", "b - b"].each do |text|
      edits = [change_span(0, 5, text, 1)]
      result = JSON.parse({changes: {doc.uri => edits}}.to_json)
      TextEdits.rename(check, result, [doc]).should eq(text == "b + b" ? "pass" : "wrong")
    end
  end
end

describe Matcher do
  it "accepts a declaration range but keeps references and explicit link selections precise" do
    doc = Document.new("a", "file:///a", "def foo\nend", [] of Check,
      {"foo" => Label.new(0, 4, 3), "end" => Label.new(1, 0, 3)})
    range = {start: {line: 0, character: 0}, end: {line: 1, character: 3}}
    result = JSON.parse({uri: doc.uri, range: range}.to_json)
    link = JSON.parse([{targetUri: doc.uri, targetSelectionRange: range}].to_json)
    check = Check.new(0, 4, "definition", "foo")
    Matcher.judge(check, result, [doc]).should eq("pass")
    Matcher.judge(check, link, [doc]).should eq("wrong")
    Matcher.judge(Check.new(0, 4, "references", "foo"), result, [doc]).should eq("wrong")
    Matcher.judge(Check.new(0, 4, "definition", "end"), result, [doc]).should eq("wrong")
  end
end
