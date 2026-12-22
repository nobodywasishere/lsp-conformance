require "./support/semantic_run"

describe "Formatting on type and before save" do
  it "tracks the typed line through incremental shifts without repeating the manual save" do
    semantic_run("format-timed", "format_events", check_only: false) do |suite, messages|
      suite.counts.should eq({"pass" => 3})
      suite.edits.size.should be > 0
      suite.edits.size.should eq(suite.edit_total)
      suite.warm.size.should eq(suite.warm_total)
      messages.count { |msg| msg["method"] == "textDocument/willSaveWaitUntil" }.should eq(1)
      messages.count { |msg| msg["method"] == "textDocument/willSave" }.should eq(1)
    end
  end

  it "accepts simultaneous insertions and whole-document replacements with normalized line endings" do
    %w[small whole].each do |mode|
      semantic_run("format-#{mode}", "format_events") do |suite, messages|
        suite.features["onTypeFormatting"].should eq({"pass" => 2})
        suite.features["willSaveWaitUntil"].should eq({"pass" => 1})
        requests = messages.select { |msg| msg["method"] == "textDocument/onTypeFormatting" }
        requests.map(&.["params"]["ch"].as_s).should eq([")", "\n"])
        requests.map(&.["params"]["position"]).should eq(JSON.parse(%([{"line":0,"character":14},{"line":1,"character":0}])))
        model = WireModel.new
        requests.each do |request|
          params = request["params"]
          model.valid?("textDocument/onTypeFormatting", "params", params).should be_true
          params["options"].should eq(JSON.parse(%({"tabSize":2,"insertSpaces":true})))
        end

        save = messages.select(&.["method"].as_s.starts_with?("textDocument/willSave"))
        save.map(&.["method"].as_s).should eq(%w[textDocument/willSave textDocument/willSaveWaitUntil])
        save.first["params"].should eq(save.last["params"])
        save.last["params"]["reason"].should eq(1)
        model.valid?("textDocument/willSaveWaitUntil", "params", save.last["params"]).should be_true
        messages.none?(&.["method"].as_s.in?("textDocument/didSave", "textDocument/didChange")).should be_true
      end
    end
  end

  it "only issues advertised triggers and distinguishes willSave from willSaveWaitUntil" do
    semantic_run("format-trigger-only", "format_events") do |suite, messages|
      suite.counts.should eq({"unsupported" => 2, "pass" => 1})
      requests = messages.select { |msg| msg["method"] == "textDocument/onTypeFormatting" }
      requests.map(&.["params"]["ch"].as_s).should eq(["\n"])
      messages.none?(&.["method"].as_s.starts_with?("textDocument/willSave")).should be_true
    end

    semantic_run("format-wait-only", "format_events") do |suite, messages|
      suite.counts.should eq({"unsupported" => 2, "pass" => 1})
      messages.none? { |msg| msg["method"] == "textDocument/willSave" }.should be_true
    end

    semantic_run("format-disabled", "format_events") do |suite, messages|
      suite.counts.should eq({"unsupported" => 3})
      messages.none?(&.["method"].as_s.in?("textDocument/onTypeFormatting", "textDocument/willSaveWaitUntil")).should be_true
    end
  end

  it "rejects incorrect source, overlapping edits and UTF-16 surrogate splits" do
    %w[wrong overlap split].each do |mode|
      semantic_run("format-#{mode}", "format_events") do |suite, _|
        suite.counts.should eq({"wrong" => 3})
      end
    end
  end

  it "accepts null or empty save proposals for clean source and leaves absent optional changes unobserved" do
    %w[empty null].each do |mode|
      semantic_run("format-#{mode}", "save_clean") do |suite, _|
        suite.counts.should eq({"pass" => 1})
      end
      semantic_run("format-#{mode}", "format_events") do |suite, _|
        suite.counts.should eq({"missing" => 2, "unobserved" => 1})
      end
    end
    semantic_run("format-wrong", "save_clean") do |suite, _|
      suite.counts.should eq({"wrong" => 1})
    end
  end

  it "rejects misplaced or unrelated triggers and inconsistent clean markers" do
    expect_raises(Exception, /last typed/) { Fixture.new("a", "p(1)\n#   ^ onTypeFormatting: ; -> p 1") }
    expect_raises(Exception, /line end/) { Fixture.new("a", "p(1)\n#  ^ onTypeFormatting: ) -> p 1") }
    expect_raises(Exception, /unchanged/) { Fixture.new("a", "p 1\n# @0 willSaveWaitUntil.unchanged: p 2") }
  end
end
