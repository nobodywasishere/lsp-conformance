require "spec"
require "../src/workspace_settings"

describe WorkspaceSettings do
  it "delivers a compiler target only to its assigned document and only for sections containing it" do
    settings = WorkspaceSettings.new("/project")
    triple = "aarch64-unknown-linux-gnu"
    settings.targets["/project/target-1.cr"] = triple
    uri = "file:///project/target-1.cr"
    items = [{section: WorkspaceSettings::TRIPLE},
             {scopeUri: uri, section: WorkspaceSettings::SECTION},
             {scopeUri: "file://remote/project/target-1.cr", section: WorkspaceSettings::TRIPLE},
             {scopeUri: "file:///project/target-1.cr?test", section: WorkspaceSettings::TRIPLE}]
    settings.answer(JSON.parse({items: items}.to_json)).should eq(JSON.parse("[null,[],null,null]"))
    settings.delivered.should be_empty

    whole = {items: [{scopeUri: uri}]}
    result = settings.answer(JSON.parse(whole.to_json)) || fail "Missing settings"
    result.first["crystalFixture"]["target"].should eq(triple)
    settings.delivered.to_a.should eq([triple])
    settings.scoped.should be_empty
  end

  it "returns a scoped section, whole configuration or leaf without changing the global default" do
    settings = WorkspaceSettings.new("/project")
    settings.changed = true
    uri = "file:///project/stock%20labels.cr"
    items = [{scopeUri: uri, section: "crystalFixture"}, {scopeUri: uri},
             {scopeUri: uri, section: WorkspaceSettings::SECTION}, {section: ""}]
    values = settings.answer(JSON.parse({items: items}.to_json)) || fail "Expected scoped results"
    values[0]["compileFlags"].should eq(values[2])
    values[1]["crystalFixture"].should eq(values[0])
    values[2].should eq(JSON.parse(%(["fixture_labels"])))
    values[3]["crystalFixture"]["compileFlags"].as_a.should be_empty
  end

  it "isolates foreign hosts, queries, fragments and same-named files in other roots" do
    settings = WorkspaceSettings.new("/project")
    settings.changed = true
    uris = %w[file://remote/project/stock%20labels.cr file:///other/stock%20labels.cr
      file:///project/stock%20labels.cr?mode=other file:///project/stock%20labels.cr#copy]
    items = uris.map { |uri| {scopeUri: uri, section: WorkspaceSettings::SECTION} }
    values = settings.answer(JSON.parse({items: items}.to_json)) || fail "Expected default results"
    values.all?(&.as_a.empty?).should be_true
    settings.scoped.should be_empty
  end

  it "rejects a malformed batch atomically and accepts an empty one" do
    settings = WorkspaceSettings.new("/project")
    items = [{scopeUri: "file:///project/stock%20labels.cr"}, {scopeUri: false}]
    settings.answer(JSON.parse({items: items}.to_json)).should be_nil
    settings.scoped.should be_empty
    settings.answered.should eq(0)
    settings.answer(JSON.parse(%({"items":[]}))).should eq([] of JSON::Any)
    settings.answered.should eq(1)
  end
end
