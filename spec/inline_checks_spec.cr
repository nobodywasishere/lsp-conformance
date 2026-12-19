require "./support/semantic_run"

describe InlineChecks do
  it "sends valid explicit and automatic requests and synthetic frame locations in UTF-16" do
    semantic_run("valid", "inline") do |suite, messages|
      suite.counts.should eq({"pass" => 4})
      model = WireModel.new
      requests = messages.select(&.["method"].as_s.starts_with?("textDocument/inline"))
      requests.size.should eq(4)
      requests.each do |request|
        model.valid?(request["method"].as_s, "params", request["params"]).should be_true
      end

      explicit, value, automatic, _ = requests.map(&.["params"])
      explicit["position"]["character"].should eq(14)
      explicit["context"]["triggerKind"].should eq(1)
      automatic["context"]["triggerKind"].should eq(2)
      value["context"]["stoppedLocation"]["start"]["character"].should eq(11)
      value["context"]["stoppedLocation"]["end"]["character"].should eq(20)
      messages.none?(&.["method"].as_s.==("workspace/executeCommand")).should be_true
    end
  end

  it "accepts replacement snippets, direct text, lookup and expression results" do
    %w[snippet lookup expr].each do |mode|
      semantic_run(mode, "inline") do |suite, _|
        suite.features["inlineCompletion"].should eq({"pass" => 2})
        suite.features["inlineValue"].should eq({"pass" => 2})
      end
    end
  end

  it "rejects destructive edits, filtered suggestions, unrelated names and stale numbers" do
    %w[wrong filter].each do |mode|
      semantic_run(mode, "inline") do |suite, _|
        suite.counts.should eq({"wrong" => 4})
      end
    end
  end

  it "distinguishes unavailable providers from null and empty answers" do
    semantic_run("disabled", "inline") do |suite, messages|
      suite.counts.should eq({"unsupported" => 4})
      messages.none?(&.["method"].as_s.starts_with?("textDocument/inline")).should be_true
    end
    semantic_run("empty", "inline") do |suite, _|
      suite.counts.should eq({"missing" => 4})
    end
  end

  it "gates each provider independently" do
    {"values" => "inlineCompletion", "suggestions" => "inlineValue"}.each do |mode, absent|
      semantic_run(mode, "inline") do |suite, messages|
        suite.counts.should eq({"unsupported" => 2, "pass" => 2})
        messages.none? { |msg| msg["method"] == "textDocument/#{absent}" }.should be_true
      end
    end
  end

  it "checks word replacement, shifted lines, malformed spans and unresolved snippet variables" do
    doc = Document.new("a", "file:///a", "puts fee\n", [] of Check)
    doc.change(true)
    check = Check.new(1, 8, "inlineCompletion", "puts fee_total")
    range = {start: {line: 1, character: 5}, end: {line: 1, character: 8}}
    edit = {insertText: "fee_total"}
    Matcher.judge(check, JSON.parse([edit].to_json), [doc]).should eq("pass")
    Matcher.judge(check, JSON.parse([edit.merge(range: range)].to_json), [doc]).should eq("pass")
    wrong = range.merge(start: {line: 0, character: 5})
    Matcher.judge(check, JSON.parse([edit.merge(range: wrong)].to_json), [doc]).should eq("wrong")
    dynamic = {insertText: {kind: "snippet", value: "$TM_SELECTED_TEXT"}}
    Matcher.judge(check, JSON.parse([dynamic].to_json), [doc]).should eq("unobserved")
    mirror = {insertText: {kind: "snippet", value: "${1:_total}$1"}}
    Matcher.judge(check, JSON.parse([mirror].to_json), [doc]).should eq("wrong")
  end

  it "requires the marked span and honors case sensitivity and expression identity" do
    check = Check.new(0, 5, "inlineValue", "fee -> 40")
    doc = Document.new("a", "file:///a", "puts fee", [check])
    range = {start: {line: 0, character: 5}, end: {line: 0, character: 8}}
    lookup = {range: range, caseSensitiveLookup: false, variableName: "FEE"}
    Matcher.judge(check, JSON.parse([lookup].to_json), [doc]).should eq("pass")
    Matcher.judge(check, JSON.parse([lookup.merge(caseSensitiveLookup: true)].to_json), [doc]).should eq("wrong")
    wrong = range.merge(start: {line: 0, character: 4})
    bad = [{range: wrong, text: "40"}, {range: range, expression: "fee + 1"}]
    Matcher.judge(check, JSON.parse(bad.to_json), [doc]).should eq("wrong")
  end

  it "rejects markers that cannot be verified" do
    expect_raises(Exception, /extended source/) { Fixture.new("a", "puts fee\n#       ^ inlineCompletion: puts fee") }
    expect_raises(Exception, /local variable/) { Fixture.new("a", "puts fee\n#    ^ inlineValue: foo -> 40") }
    expect_raises(Exception, /local variable/) { Fixture.new("a", "puts fee\n#     ^ inlineValue: ee -> 40") }
  end
end
