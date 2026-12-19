require "./support/semantic_run"

describe "Semantic token changes" do
  it "applies unordered integer splices to the pre-change stream and chains the returned ID into undo" do
    %w[token_literal token_comment].each do |fixture|
      semantic_run("tokens-incremental", fixture) do |suite, messages|
        suite.counts.should eq({"pass" => 1})
        suite.freshness.map(&.first_status).should eq(["pass", "pass"])
        first = messages.index! { |msg| msg["method"] == "textDocument/didChange" }
        sequence = messages[first, 4]
        sequence.map(&.["method"].as_s).should eq(%w[textDocument/didChange textDocument/semanticTokens/full/delta
          textDocument/didChange textDocument/semanticTokens/full/delta])
        sequence[1]["params"]["previousResultId"].should eq("full:💎:1")
        sequence[3]["params"]["previousResultId"].should eq("delta:2")
        change = sequence[0]["params"]["contentChanges"][0]
        change["range"]["start"]["character"].should eq(fixture == "token_literal" ? 11 : 8)
        change["text"].should eq(fixture == "token_literal" ? "\"x\"" : "+ 34")
        sequence[2]["params"]["contentChanges"][0]["text"].should eq(fixture == "token_literal" ? "123" : "# 34")
      end
    end
  end

  it "accepts complete replacement streams and refreshes an absent ID before undo" do
    %w[full no-next-id].each do |mode|
      semantic_run("tokens-#{mode}", "token_literal") do |suite, messages|
        suite.freshness.map(&.first_status).should eq(["pass", "pass"])
        requests = messages.select { |msg| msg["method"] == "textDocument/semanticTokens/full" }
        requests.size.should eq(mode == "full" ? 2 : 3)
        last = messages.reverse_each.find! { |msg| msg["method"] == "textDocument/semanticTokens/full/delta" }
        last["params"]["previousResultId"].should eq("full:💎:2")
      end
    end
  end

  it "reports stale first answers in both directions and uses their updated IDs on retry" do
    semantic_run("tokens-stale", "token_literal") do |suite, messages|
      suite.freshness.map(&.first_status).should eq(["stale", "stale"])
      suite.freshness.map(&.attempts).should eq([2, 2])
      suite.freshness.all?(&.correct_ms).should be_true
      ids = messages.select { |msg| msg["method"] == "textDocument/semanticTokens/full/delta" }
      ids.map(&.["params"]["previousResultId"].as_s).last(4).should eq(["full:💎:1", "delayed:2", "delta:2", "delayed:3"])
    end
  end

  it "restores the original source without scoring undo when the server stays stale" do
    semantic_run("tokens-stuck", "token_literal") do |suite, messages|
      suite.freshness.size.should eq(1)
      sample = suite.freshness.first
      sample.first_status.should eq("stale")
      sample.attempts.should be > 1
      sample.correct_ms.should be_nil
      changes = messages.select { |msg| msg["method"] == "textDocument/didChange" }
      changes.map(&.["params"]["contentChanges"][0]["text"].as_s).should eq(["\"x\"", "123"])
    end
  end

  it "rejects malformed edits or streams without poisoning the last valid base" do
    %w[bounds overlap ambiguous truncated legend].each do |mode|
      semantic_run("tokens-#{mode}", "token_comment") do |suite, messages|
        status = mode.in?("legend", "truncated") ? "wrong" : "error"
        suite.freshness.map(&.first_status).should eq([status, status])
        suite.freshness.all?(&.correct_ms).should be_true
        ids = messages.select { |msg| msg["method"] == "textDocument/semanticTokens/full/delta" }
        ids.none? { |msg| msg["params"]["previousResultId"] == "bad" }.should be_true
      end
    end
  end

  it "skips missing delta support and reports missing IDs as unobserved" do
    {"disabled" => "unsupported", "no-id" => "unobserved"}.each do |mode, status|
      semantic_run("tokens-#{mode}", "token_literal") do |suite, messages|
        suite.counts.should eq({status => 1})
        suite.freshness.first.first_status.should eq(status)
        messages.none?(&.["method"].as_s.in?("textDocument/didChange", "textDocument/semanticTokens/full/delta")).should be_true
        report = Report.new(check_only: true)
        report.add("mock", suite, 0.0, 0, 0)
        output = IO::Memory.new
        report.print(output)
        output.to_s.should contain("| mock | 0/0 | 0/0 | - | 1 |")
      end
    end
  end

  it "requires a valid UTF-16 cursor in both token versions" do
    ["7", "💎"].each do |replacement|
      file = Fixture.new("a.cr", "p 123\n# ^ edit: #{replacement}\n#  ^ semanticTokensDelta: number\n#  ^ after.semanticTokensDelta: string")
      expect_raises(Exception, /both versions/) { Project.new("", [file]).validate }
    end
  end
end
