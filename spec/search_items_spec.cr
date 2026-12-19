require "./support/semantic_run"

describe "Linked editing" do
  it "matches either endpoint in any order and rejects duplicate, unrelated and extra ranges" do
    semantic_run("valid", "linked") do |suite, messages|
      suite.counts.should eq({"pass" => 2})
      requests = messages.select { |msg| msg["method"] == "textDocument/linkedEditingRange" }
      requests.map(&.["params"]["position"]["line"].as_i).should eq([0, 4])
    end

    %w[duplicate wrong extra].each do |mode|
      semantic_run(mode, "linked") do |suite, _|
        suite.counts.should eq({"wrong" => 2})
      end
    end
  end

  it "skips unadvertised providers entirely" do
    %w[linked monikers].each do |fixture|
      semantic_run("disabled", fixture) do |suite, messages|
        suite.counts.keys.should eq(["unsupported"])
        messages.none?(&.["method"].as_s.in?("textDocument/linkedEditingRange", "textDocument/moniker")).should be_true
      end
    end
  end
end

describe Monikers do
  it "queries the declaration file and limits document identities to their originating document" do
    semantic_run("project", "project") do |suite, messages|
      suite.counts.should eq({"pass" => 2})
      requests = messages.select { |msg| msg["method"] == "textDocument/moniker" }
      requests.map(&.["params"]["textDocument"]["uri"].as_s).should eq(["file:///main.cr", "file:///gate.cr"])
    end
    semantic_run("local", "project") do |suite, _|
      suite.features["moniker"].should eq({"unobserved" => 1})
    end
  end

  it "compares references to both declarations without relying on identifier spelling or kind" do
    semantic_run("valid", "monikers") do |suite, messages|
      suite.counts.should eq({"pass" => 4})
      requests = messages.select { |msg| msg["method"] == "textDocument/moniker" }
      requests.map(&.["params"]["position"]["line"].as_i).should eq([14, 1, 14, 8, 17, 8, 17, 1])
    end

    %w[collision swapped].each do |mode|
      semantic_run(mode, "monikers") do |suite, _|
        suite.counts.should eq({"wrong" => 2, "pass" => 2})
      end
    end
  end

  it "requires comparable identifiers before drawing either conclusion" do
    semantic_run("disjoint", "monikers") do |suite, _|
      suite.counts.should eq({"unobserved" => 4})
    end

    check = Check.new(1, 5, "moniker.same", "declaration")
    item = {scheme: "test", identifier: "42", unique: "document"}
    pair = {local: false, left: [item], right: [item]}
    Monikers.judge(check, JSON.parse(pair.to_json)).should eq("unobserved")
    project = item.merge(unique: "project")
    pair = pair.merge(left: [project], right: [project])
    Monikers.judge(check, JSON.parse(pair.to_json)).should eq("pass")
    Monikers.judge(check, JSON.parse(pair.merge(right: nil).to_json)).should eq("missing")
  end
end

describe SearchItems do
  it "accepts typed completion labels while preserving ownership and method boundaries" do
    check = Check.new(0, 0, "completion.documentation", "lookup -> the requested item")
    ["lookup() : Int32", "lookup(key : String) : Foo::Bar?", "lookup : String"].each do |label|
      item = {label: label, documentation: "Returns the requested item."}
      Matcher.judge(check, JSON.parse([item].to_json), [] of Document).should eq("pass")
    end

    ["lookup_all()", "lookup::Other", "Other#lookup() : Int32"].each do |label|
      EditorResults.completion_name(label).should_not eq("lookup")
    end
  end

  it "accepts eager arrays and declaration ranges without sending resolve requests" do
    semantic_run("eager", "search_items") do |suite, messages|
      suite.counts.should eq({"pass" => 2})
      messages.none?(&.["method"].as_s.ends_with?("/resolve")).should be_true
    end
  end

  it "forwards opaque symbol and inherited completion data and scores the resolved semantics" do
    semantic_run("lazy", "search_items") do |suite, messages|
      suite.counts.should eq({"pass" => 2})
      suite.features["completionItem/resolve"].should eq({"pass" => 1})
      suite.features["workspaceSymbol/resolve"].should eq({"pass" => 1})
      completion = messages.find! { |msg| msg["method"] == "completionItem/resolve" }["params"]
      completion["data"].should eq(JSON.parse(%({"opaque":[1,null,"💎"]})))
      completion["sortText"].should eq("001")
      symbol = messages.find! { |msg| msg["method"] == "workspaceSymbol/resolve" }["params"]
      symbol["data"].should eq(JSON.parse(%({"nested":[false,0,"id"]})))
      symbol["name"].should eq("ShippingManifest")
    end
  end

  it "rejects swapped items, wrong ranges and unavailable details" do
    semantic_run("swapped", "search_items") do |suite, _|
      suite.counts.should eq({"wrong" => 2})
    end
    semantic_run("wrong", "search_items") do |suite, _|
      suite.features["workspaceSymbol/resolve"].should eq({"wrong" => 1})
    end
    semantic_run("disabled", "search_items") do |suite, messages|
      suite.counts.should eq({"unobserved" => 2})
      messages.none?(&.["method"].as_s.ends_with?("/resolve")).should be_true
    end
  end

  it "preserves explicit data and rejects documentation on a different item" do
    check = Check.new(0, 0, "completion.documentation", "lookup -> the requested item")
    list = JSON.parse(%({"itemDefaults":{"data":123},"items":[{"label":"lookup","data":null},{"label":"other","documentation":"the requested item"}]}))
    SearchItems.unpack(list, check)[0]["data"].raw.should be_nil
    Matcher.judge(check, list, [] of Document).should eq("unobserved")
    list["items"][0].as_h["documentation"] = JSON::Any.new("different text")
    Matcher.judge(check, list, [] of Document).should eq("wrong")
  end
end
