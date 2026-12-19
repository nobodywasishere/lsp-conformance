require "spec"
require "../src/check"

describe Check do
  it "uses UTF-16 offsets and anchors stacked checks to the same source line" do
    checks = Check.parse("a😀b\n# ^ hover: String\n# ^ definition: 1")
    checks.map { |check| {check.line, check.character} }.should eq([{0, 3}, {0, 3}])
  end

  it "rejects a cursor past the source" do
    expect_raises(Exception, /Invalid cursor/) { Check.parse("x\n# ^ hover: String") }
  end

  it "matches type tokens in markup and marked strings" do
    check = Check.new(0, 0, "hover", "Int32")
    check.judge(JSON.parse(%({"contents":{"kind":"markdown","value":"x : Int32"}})), "").should eq("pass")
    check.judge(JSON.parse(%({"contents":["UInt32"]})), "").should eq("wrong")
    check.judge(JSON.parse(%({"contents":[]})), "").should eq("missing")
  end

  it "checks definition links and rejects extraneous destinations" do
    check = Check.new(0, 0, "definition", "2")
    link = %({"targetUri":"file:///a","targetSelectionRange":{"start":{"line":1}}})
    other = %({"uri":"file:///b","range":{"start":{"line":1}}})
    check.judge(JSON.parse("[#{link}]"), "file:///a").should eq("pass")
    check.judge(JSON.parse("[#{link},#{other}]"), "file:///a").should eq("wrong")
    check.judge(JSON.parse("null"), "file:///a").should eq("missing")
  end
end
