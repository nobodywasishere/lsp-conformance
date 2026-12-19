require "spec"
require "../src/benchmark"

describe Document do
  it "shifts the cursor and destination, then restores both" do
    check = Check.new(1, 2, "definition", "1")
    doc = Document.new("a.cr", "file:///a.cr", "x = 1\np x", [check])
    origin = {line: 0, character: 0}
    next_line = {line: 1, character: 0}

    insert = doc.change(incremental: true)
    insertion = {start: origin, end: origin}
    insert[:contentChanges].should eq([{range: insertion, text: "\n"}])
    insert[:textDocument][:version].should eq(2)
    doc.adjusted(check).should eq(Check.new(2, 2, "definition", "2"))

    remove = doc.change(incremental: true)
    deletion = {start: origin, end: next_line}
    remove[:contentChanges].should eq([{range: deletion, text: ""}])
    remove[:textDocument][:version].should eq(3)
    doc.adjusted(check).should eq(check)
  end

  it "sends complete text for full sync and keeps hover expectations" do
    check = Check.new(0, 0, "hover", "Int32")
    doc = Document.new("a.cr", "file:///a.cr", "42", [check])

    change = doc.change(incremental: false)
    change[:contentChanges].should eq([{text: "\n42"}])
    doc.adjusted(check).should eq(Check.new(1, 0, "hover", "Int32"))
  end
end
