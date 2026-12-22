require "spec"
require "../src/fixture"
require "../src/benchmark"

private def postfix_hover(line : String, contents, occurrence : Int32 = 0) : String
  path = "fixtures/language/flow/postfix.cr"
  fixture = Fixture.new(path, File.read(path))
  lines = fixture.text.lines
  check = fixture.checks.select { |marker| lines[marker.line].strip == line }[occurrence]
  Matcher.judge(check, JSON.parse({contents: contents}.to_json), [] of Document)
end

describe "postfix conditionals" do
  it "narrows opposite sides of a type test only within the guarded expression" do
    positive = "p item if item.is_a?(String)"
    negative = "p item unless item.is_a?(String)"
    postfix_hover(positive, {kind: "plaintext", value: "item : String"}).should eq("pass")
    postfix_hover(negative, {language: "crystal", value: "Int32"}).should eq("pass")
    postfix_hover(positive, "item : Int32 | String").should eq("wrong")
    postfix_hover(negative, "String").should eq("wrong")
    postfix_hover("p item", "(Int32|String)").should eq("pass")
    postfix_hover("p item", "String").should eq("wrong")
  end

  it "keeps the skipped assignment path, including a previous value or implicit nil" do
    postfix_hover("p length", "length : Nil | Int32").should eq("pass")
    postfix_hover("p length", "Int32").should eq("wrong")
    postfix_hover("p length", "length : ~Int32?").should eq("wrong")
    postfix_hover("p length", "length = word.size if word").should eq("missing")
    postfix_hover("p description", "String | Symbol").should eq("pass")
    postfix_hover("p description", "String?").should eq("wrong")
  end

  it "distinguishes the fallthrough type from the method result after early returns" do
    postfix_hover("p item", "String", occurrence: 1).should eq("pass")
    postfix_hover("p item", "String | Int32", occurrence: 1).should eq("wrong")
    postfix_hover("p entry", ["String", "local variable"]).should eq("pass")
    postfix_hover("p entry", "entry : String?").should eq("wrong")
    postfix_hover("p size", "size : (Int32 | Nil)").should eq("pass")
    postfix_hover("p size", "Int32").should eq("wrong")
    markdown = {kind: "markdown", value: "```crystal\nlabel : String|Symbol\n```"}
    postfix_hover("p label", markdown).should eq("pass")
    postfix_hover("p label", "Symbol").should eq("wrong")
  end

  it "excludes exited paths from loop locals and includes both break values in the result" do
    ["p candidate", "p current"].each do |line|
      postfix_hover(line, "String").should eq("pass")
      postfix_hover(line, "Nil | String").should eq("wrong")
    end

    postfix_hover("p first_size", "Int32 | Symbol").should eq("pass")
    postfix_hover("p first_size", "Int32 | Nil | Symbol").should eq("wrong")
    postfix_hover("p first_size", "Symbol").should eq("wrong")
  end
end
