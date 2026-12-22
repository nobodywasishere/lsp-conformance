require "./support/semantic_run"

describe DocumentDiagnostics do
  it "scopes opaque previous IDs to the reported URI and accepts primary and related unchanged reports" do
    semantic_run("pull-cached", "document_diagnostics") do |suite, messages|
      suite.counts.should eq({"pass" => 3})
      suite.freshness.map(&.first_status).should eq(["pass", "pass"])
      init = messages.first["params"]["capabilities"]["textDocument"]
      init["diagnostic"]["relatedDocumentSupport"].as_bool.should be_true
      params = pulls(messages)
      params.map(&.["previousResultId"]?.try(&.as_s)).should eq([nil, "amount:1", "related:2", "direct:💎", "direct:💎", "clean"])
      params.map(&.["partialResultToken"]).uniq!.size.should eq(6)
      model = WireModel.new
      params.each do |request|
        request["identifier"].should eq("parcel:💎")
        model.valid?("textDocument/diagnostic", "params", request).should be_true
      end

      changes = messages.select { |msg| msg["method"] == "textDocument/didChange" }
      changes.map(&.["params"]["contentChanges"][0]["text"].as_s).should eq(["12", "\"12\""])
      changes.all? { |msg| msg["params"]["textDocument"]["uri"] == "file:///amount.cr" }.should be_true
    end
  end

  it "accepts token-matched streamed reports, ignores unrelated progress and supports full replacements" do
    %w[partial mixed full].each do |mode|
      semantic_run("pull-#{mode}", "document_diagnostics") do |suite, messages|
        suite.counts.should eq({"pass" => 3})
        suite.freshness.map(&.first_status).should eq(["pass", "pass"])
        if mode == "full"
          pulls(messages).last(3).none?(&.["previousResultId"]?).should be_true
        end
      end
    end
  end

  it "recognizes stale unchanged data after changing a dependency and again after undo" do
    semantic_run("pull-late", "document_diagnostics") do |suite, messages|
      suite.freshness.map(&.first_status).should eq(["stale", "stale"])
      suite.freshness.map(&.attempts).should eq([2, 2])
      suite.freshness.all?(&.correct_ms).should be_true
      pulls(messages).count { |params| params["previousResultId"]? == "lagging" }.should eq(2)
    end
  end

  it "does not count absent or foreign related results as evidence" do
    %w[omitted foreign].each do |mode|
      semantic_run("pull-#{mode}", "document_diagnostics") do |suite, messages|
        suite.counts.should eq({"pass" => 2, "unobserved" => 1})
        pulls(messages)[2]["previousResultId"]?.should be_nil
        suite.freshness.map(&.first_status).should eq(["pass", "pass"])
      end
    end
  end

  it "rejects orphan unchanged reports and discards incomplete streams atomically" do
    semantic_run("pull-orphan", "document_diagnostics") do |suite, messages|
      suite.counts.should eq({"wrong" => 3})
      pulls(messages).none?(&.["previousResultId"]?).should be_true
    end
    %w[broken missing-primary].each do |mode|
      semantic_run("pull-#{mode}", "document_diagnostics") do |suite, messages|
        suite.counts.should eq({"wrong" => 2, "pass" => 1})
        pulls(messages).first(3).none?(&.["previousResultId"]?).should be_true
      end
    end
  end

  it "does not treat a cached warning as the expected error" do
    semantic_run("pull-warning", "document_diagnostics") do |suite, _|
      suite.counts.should eq({"pass" => 1, "wrong" => 2})
      suite.freshness.first.first_status.should eq("baseline failed")
    end
  end

  it "gates related pulls and cross-file edits independently of ordinary document support" do
    semantic_run("pull-disabled", "document_diagnostics") do |suite, messages|
      suite.counts.should eq({"unobserved" => 2, "unsupported" => 1})
      pulls(messages).should be_empty
    end
    semantic_run("pull-local", "document_diagnostics") do |suite, messages|
      suite.counts.should eq({"pass" => 2, "unsupported" => 1})
      pulls(messages).size.should eq(2)
      suite.freshness.first.first_status.should eq("unsupported")
    end
  end

  it "rejects a related marker referencing the same file" do
    file = Fixture.new("a.cr", "x = 1\n# @0 label: self\n# @0 diagnostic.related: self -> error")
    expect_raises(Exception, /different source/) { Project.new("", [file]).validate }
  end
end

private def pulls(messages)
  messages.select { |msg| msg["method"] == "textDocument/diagnostic" }.map(&.["params"])
end
