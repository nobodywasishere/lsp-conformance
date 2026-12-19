require "spec"
require "../src/wire_model"

describe WireModel do
  model = WireModel.new

  it "distinguishes explicit null optionals from missing or invalid required fields" do
    compatible = WireModel.new(optional_nulls: true)
    method = "textDocument/foldingRange"
    value = JSON.parse(%([{"startLine":2,"endLine":4,"kind":null}]))
    model.valid?(method, "result", value).should be_false
    compatible.valid?(method, "result", value).should be_true
    compatible.valid?(method, "result", JSON.parse(%([{"startLine":null,"endLine":4}]))).should be_false
  end

  it "loads all LSP 3.18 requests and notifications in both directions" do
    model.methods.size.should eq(95)
    model.methods.values.count(&.["result"]?).should eq(69)
    model.methods["workspace/configuration"]["messageDirection"].should eq("serverToClient")
  end

  it "validates inherited fields, integer bounds, optional members and extensions" do
    request = "textDocument/hover"
    params = {textDocument: {uri: "file:///x"}, position: {line: 0, character: 2}, extra: true}
    model.valid?(request, "params", JSON.parse(params.to_json)).should be_true
    model.valid?(request, "params", JSON.parse("{}")).should be_false

    [-1_i64, 2147483648_i64].each do |line|
      invalid = params.merge(position: {line: line, character: 0})
      model.valid?(request, "params", JSON.parse(invalid.to_json)).should be_false
    end
  end

  it "accepts legal result unions without accepting missing required fields" do
    method = "textDocument/hover"
    ["null", %({"contents":"a"}), %({"contents":[{"language":"crystal","value":"Int32"}]}),
     %({"contents":{"kind":"markdown","value":"**hello**"}})].each do |json|
      model.valid?(method, "result", JSON.parse(json)).should be_true
    end

    ["{}", %({"contents":{"kind":"plaintext"}}), %({"contents":"a","range":false})].each do |json|
      model.valid?(method, "result", JSON.parse(json)).should be_false
    end
  end

  it "validates maps and tuple arity as well as notification parameters" do
    method = "textDocument/rename"
    model.valid?(method, "result", JSON.parse(%({"changes":{"uri":[]}}))).should be_true
    model.valid?(method, "result", JSON.parse(%({"changes":{"uri":[false]}}))).should be_false
    model.valid?("exit", "params", JSON.parse("null")).should be_true
    model.valid?("exit", "params", JSON.parse("{}")).should be_false

    json = %({"signatures":[{"label":"f(x)","parameters":[{"label":[2,3]}]}]})
    model.valid?("textDocument/signatureHelp", "result", JSON.parse(json)).should be_true
    model.valid?("textDocument/signatureHelp", "result", JSON.parse(json.sub("2,3", "2"))).should be_false
  end
end
