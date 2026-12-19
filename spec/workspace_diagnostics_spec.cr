require "./support/semantic_run"

describe WorkspaceDiagnostics do
  it "replaces a rotated ID and drops it when a later full report has no ID" do
    semantic_run("diagnostics-rotate", "workspace_diagnostics") do |suite, messages|
      suite.freshness.map(&.first_status).should eq(["pass", "pass"])
      pulls = messages.select { |msg| msg["method"] == "workspace/diagnostic" }
      ids = pulls.map do |msg|
        previous = msg["params"]["previousResultIds"].as_a
        previous.find { |entry| entry["uri"] == "file://localhost/main.cr" }.try(&.["value"].as_s)
      end
      ids.should eq([nil, "error:💎", "rotated", nil, "clean"])
    end
  end

  it "does not commit partial results from a malformed response" do
    semantic_run("diagnostics-broken", "workspace_diagnostics") do |suite, messages|
      suite.counts.should eq({"wrong" => 1, "pass" => 1})
      pulls = messages.select { |msg| msg["method"] == "workspace/diagnostic" }
      pulls[1]["params"]["previousResultIds"].as_a.should be_empty
    end
  end

  it "merges token-scoped partial results and reuses per-file IDs across changes and undo" do
    semantic_run("diagnostics-partial", "workspace_diagnostics") do |suite, messages|
      suite.counts.should eq({"pass" => 2})
      suite.freshness.map(&.first_status).should eq(["pass", "pass"])
      pulls = messages.select { |msg| msg["method"] == "workspace/diagnostic" }.map(&.["params"])
      pulls.size.should eq(5)
      pulls.map(&.["partialResultToken"]).uniq!.size.should eq(5)
      model = WireModel.new
      pulls.each do |params|
        params["identifier"].should eq("mock:💎")
        model.valid?("workspace/diagnostic", "params", params).should be_true
      end

      ids = pulls.map do |params|
        params["previousResultIds"].as_a.to_h { |entry| {entry["uri"].as_s, entry["value"].as_s} }
      end
      ids.first.should be_empty
      ids[1].should eq({"file:///amount.cr" => "dependency:1", "file://localhost/main.cr" => "error:💎"})
      ids.last.should eq({"file:///amount.cr" => "dependency:2", "file://localhost/main.cr" => "clean"})
      changes = messages.select { |msg| msg["method"] == "textDocument/didChange" }
      changes.map(&.["params"]["contentChanges"][0]["text"].as_s).should eq(["42", "\"42\""])
      changes.all? { |msg| msg["params"]["textDocument"]["uri"] == "file:///amount.cr" }.should be_true
    end
  end

  it "accepts reordered full reports without IDs and full synchronization" do
    semantic_run("diagnostics-full", "workspace_diagnostics") do |suite, messages|
      suite.counts.should eq({"pass" => 2})
      suite.freshness.map(&.first_status).should eq(["pass", "pass"])
      pulls = messages.select { |msg| msg["method"] == "workspace/diagnostic" }
      pulls.all?(&.["params"]["previousResultIds"].as_a.empty?).should be_true
    end
  end

  it "recognizes a stale unchanged report and waits for explicit recovery" do
    semantic_run("diagnostics-late", "workspace_diagnostics") do |suite, _|
      suite.freshness.map(&.first_status).should eq(["stale", "pass"])
      suite.freshness.first.attempts.should eq(2)
      suite.freshness.first.correct_ms.should_not be_nil
    end
  end

  it "never treats an absent report, outdated version or unknown severity as evidence" do
    %w[old omitted unspecified].each do |mode|
      semantic_run("diagnostics-#{mode}", "workspace_diagnostics") do |suite, _|
        suite.counts.should eq({"pass" => 1, "unobserved" => 1})
        suite.freshness.first.correct_ms.should be_nil
      end
    end
  end

  it "rejects uncached unchanged reports, wrong severities and misplaced errors" do
    semantic_run("diagnostics-orphan", "workspace_diagnostics") do |suite, _|
      suite.counts.should eq({"wrong" => 2})
    end
    %w[warning misplaced].each do |mode|
      semantic_run("diagnostics-#{mode}", "workspace_diagnostics") do |suite, _|
        suite.counts.should eq({"pass" => 1, "wrong" => 1})
      end
    end
  end

  it "gates workspace requests and cross-file observations separately" do
    semantic_run("diagnostics-disabled", "workspace_diagnostics") do |suite, messages|
      suite.counts.should eq({"unsupported" => 2})
      messages.none? { |msg| msg["method"] == "workspace/diagnostic" }.should be_true
    end
    semantic_run("diagnostics-local", "workspace_diagnostics") do |suite, messages|
      suite.counts.should eq({"pass" => 2})
      suite.freshness.first.first_status.should eq("unsupported")
      messages.none? { |msg| msg["method"] == "textDocument/didChange" }.should be_true
    end
  end
end
