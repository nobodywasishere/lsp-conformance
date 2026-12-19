require "spec"
require "../src/benchmark"

private def judge(key : String, expected : String, payload : String) : String
  check = Check.new(0, 0, key, expected)
  Matcher.judge(check, JSON.parse(payload), [] of Document)
end

describe Matcher do
  it "separates return types, argument types and documentation" do
    signature = "def convert(x : Int32) : String"
    markdown = "```crystal\n#{signature}\n```\nConverts Int32 to text."
    result = {contents: {kind: "markdown", value: markdown}}.to_json

    judge("hover.type", "Int32", result).should eq("wrong")
    judge("hover.type", "String", result).should eq("pass")
    judge("hover.signature", signature, result).should eq("pass")
    judge("hover.documentation", "Converts", result).should eq("pass")
    judge("hover.documentation", "def convert", result).should eq("wrong")
    judge("hover.docs", "Converts", result).should eq("pass")
  end

  it "handles marked strings, exact text and absent results" do
    result = %({"contents":[{"language":"crystal","value":"x : UInt32"},"Docs"]})
    judge("hover.type", "Int32", result).should eq("wrong")
    judge("hover.equals", "x : UInt32\nDocs", result).should eq("pass")
    judge("hover.empty", "true", %({"contents":[]})).should eq("pass")
    judge("definition.empty", "true", "null").should eq("pass")
    judge("hover.type", "Nil", "null").should eq("missing")
  end

  it "recognizes generic return types without picking up parameter types" do
    result = %({"contents":"def entries : Array(String)"})
    judge("hover.type", "Array(String)", result).should eq("pass")
    result = %({"contents":"def entries(key : String)"})
    judge("hover.type", "String", result).should eq("wrong")
  end

  it "matches item arrays and completion lists as sets of labels" do
    items = %([{"label":"foo"},{"label":"bar"},{"label":"foo"}])
    list = %({"items":#{items},"isIncomplete":false})
    judge("completion", "bar, foo", items).should eq("pass")
    judge("completion", "foo", list).should eq("wrong")
    judge("completion.includes", "foo", list).should eq("pass")
    judge("completion.excludes", "baz", list).should eq("pass")
    judge("completion.excludes", "baz", "[]").should eq("missing")
  end

  it "tracks each target document's current offset and rejects extra locations" do
    labels = {"target" => Label.new(0, 2, 1)}
    doc = Document.new("a.cr", "file:///a", "  x", [] of Check, labels)
    check = Check.new(0, 0, "definition", "target")
    range = {start: {line: 1, character: 2}}
    link = {targetUri: doc.uri, targetSelectionRange: range}
    extra = {targetUri: "file:///b", targetSelectionRange: range}
    result = JSON.parse([link].to_json)

    Matcher.judge(check, result, [doc]).should eq("wrong")
    doc.change(true)
    Matcher.judge(check, result, [doc]).should eq("pass")
    both = JSON.parse([link, extra].to_json)
    Matcher.judge(check, both, [doc]).should eq("wrong")
  end

  it "checks exact rename ranges and replacements in both workspace edit forms" do
    labels = {"arg" => Label.new(0, 0, 1)}
    doc = Document.new("a.cr", "file:///a", "x", [] of Check, labels)
    check = Check.new(0, 0, "rename", "y -> arg=x y")
    range = {start: {line: 0, character: 0}, end: {line: 0, character: 1}}
    edit = {range: range, newText: "x y"}
    changes = {changes: {doc.uri => [edit]}}
    versioned = {textDocument: {uri: doc.uri}, edits: [edit]}
    result = {documentChanges: [versioned]}.to_json

    Matcher.judge(check, JSON.parse(changes.to_json), [doc]).should eq("pass")
    Matcher.judge(check, JSON.parse(result), [doc]).should eq("pass")
    wrong = JSON.parse(result.sub("x y", "y"))
    Matcher.judge(check, wrong, [doc]).should eq("wrong")
    too_long = JSON.parse(result.sub(%("character":1), %("character":2)))
    Matcher.judge(check, too_long, [doc]).should eq("wrong")
  end
end
