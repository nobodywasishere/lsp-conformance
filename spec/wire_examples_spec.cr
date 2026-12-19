require "spec"
require "../src/wire_examples"

describe WireExamples do
  it "checks every method against the model, expanding nested values for the current workspace" do
    examples = WireExamples.new("file:///a%20b.cr")
    examples.groups.values.sum(&.as_h.size).should eq(95)
    request = examples.groups["queries"]["textDocument/hover"][0]
    request["textDocument"]["uri"].should eq("file:///a%20b.cr")
    open = examples.groups["session"]["textDocument/didOpen"][0]
    open["textDocument"]["text"].should eq(examples.text)
    examples.text.lines[request["position"]["line"].as_i][request["position"]["character"].as_i..].should start_with("paint")
  end
end
