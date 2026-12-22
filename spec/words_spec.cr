require "spec"
require "../tools/words"

private def ask(words : Words, method : String, line : Int32, character : Int32, **extra) : JSON::Any
  params = {textDocument: {uri: "file:///a.cr"}, position: {line: line, character: character}}.merge(extra)
  JSON.parse(words.answer("textDocument/#{method}", JSON.parse(params.to_json)))
end

describe Words do
  words = Words.new
  words.open("file:///a.cr", "class Bin\n  getter size : Int32 # size\nend\n💎 = bin.size; @size\n")

  it "joins equal names while ignoring comments and counting UTF-16 units" do
    starts = ask(words, "references", 3, 9).as_a.map do |item|
      point = item["range"]["start"]
      {point["line"].as_i, point["character"].as_i}
    end
    starts.should eq([{1, 9}, {3, 9}, {3, 15}])
  end

  it "prefers a declaration over an earlier use" do
    words.open("file:///b.cr", "Crate.new\nclass Crate\nend")
    params = {textDocument: {uri: "file:///b.cr"}, position: {line: 0, character: 5}}
    result = JSON.parse(words.answer("textDocument/definition", JSON.parse(params.to_json)))
    result[0]["range"]["start"]["line"].should eq(1)
    JSON.parse(words.answer("workspace/symbol", JSON.parse(%({"query":"Crate"})))).size.should eq(1)
  end

  it "keeps the sigils of renamed variables" do
    changes = ask(words, "rename", 3, 15, newName: "@total")["changes"]["file:///a.cr"].as_a
    changes.map(&.["newText"].as_s).should eq(%w[total total @total])
  end

  it "answers nothing away from a word" do
    ask(words, "hover", 2, 40).raw.should be_nil
    ask(words, "unknown", 0, 7).raw.should be_nil
    words.answer("shutdown", JSON::Any.new(nil)).should eq("null")
  end
end
