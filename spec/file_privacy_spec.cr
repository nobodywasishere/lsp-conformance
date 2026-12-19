require "spec"
require "../src/fixture"
require "../src/benchmark"

private def privacy_documents
  root = "fixtures/projects/file_privacy"
  %w[main.cr parcel.cr].map do |name|
    path = File.join(root, name)
    file = Fixture.new(path, File.read(path))
    Document.new(path, "file:///project/#{name}", file.text, file.checks, file.labels)
  end
end

private def privacy_completion(payload)
  main = privacy_documents.first
  check = main.checks.find! { |probe| probe.assertion == "completion.visible" && probe.item_name == "parcel_summary" }
  Matcher.judge(check, JSON.parse(payload.to_json), [main])
end

private def privacy_location(doc, name)
  label = doc.labels[name]
  left = {line: label.line, character: label.column}
  right = {line: label.line, character: label.column + label.width}
  {uri: doc.uri, range: {start: left, end: right}}
end

describe "file-local privacy across requires" do
  it "keeps the public and private candidates under the same typed prefix" do
    main = privacy_documents.first
    checks = main.checks.select(&.assertion.==("completion.visible"))
    checks.size.should eq(3)
    checks.each do |check|
      line = main.text.lines[check.line]
      prefix = line[0, check.character].split.last
      prefix.should_not be_empty
      ([check.item_name] + check.names).each(&.should(start_with(prefix)))
      public_item = {label: "::#{check.item_name}"}
      Matcher.judge(check, JSON.parse([public_item].to_json), [main]).should eq("pass")
      check.names.each do |name|
        leaked = [public_item, {label: "::#{name}"}]
        Matcher.judge(check, JSON.parse(leaked.to_json), [main]).should eq("wrong")
      end
    end
  end

  it "accepts typed labels, duplicates, unrelated suggestions and explicit insertions" do
    items = [{label: "other"}, {label: "::parcel_summary() : Tuple(Int32, String, Symbol)"}]
    privacy_completion(items.reverse + items).should eq("pass")
    privacy_completion({items: items, isIncomplete: false}).should eq("pass")
    privacy_completion([{label: "Summary", insertText: "parcel_summary()"}]).should eq("pass")
    privacy_completion([{label: "Summary", textEdit: {newText: "parcel_summary"}}]).should eq("pass")
  end

  it "detects hidden suggestions even in incomplete results and decorated items" do
    items = [{label: "parcel_summary"}, {label: "parcel_secret() : String"}]
    privacy_completion({items: items, isIncomplete: true}).should eq("wrong")
    privacy_completion([{label: "parcel_summary"}, {label: "Expand", insertText: "parcel_expand()"}]).should eq("wrong")
    privacy_completion([{label: "Hidden", textEdit: {newText: "::parcel_secret()"}}]).should eq("wrong")
  end

  it "requires positive evidence and treats incomplete lists without leaks as inconclusive" do
    privacy_completion(nil).should eq("missing")
    privacy_completion([] of String).should eq("missing")
    privacy_completion([{label: "other"}]).should eq("missing")
    privacy_completion({items: [{label: "parcel_summary"}], isIncomplete: true}).should eq("unobserved")
  end

  it "rejects ambiguous or malformed visibility expectations" do
    ["visible", "visible ->", " -> hidden", "same -> same", "show -> hide, hide", "show -> foo()"].each do |value|
      expect_raises(Exception) { Check.new(0, 0, "completion.visible", value).validate("") }
    end
  end

  it "resolves each same-named class and method only to its own file" do
    docs = privacy_documents
    main, library = docs
    %w[stamp key].each do |kind|
      local = privacy_location(main, "caller_#{kind}")
      remote = privacy_location(library, "library_#{kind}")
      [local, remote].each_with_index do |location, index|
        name = index.zero? ? "caller_#{kind}" : "library_#{kind}"
        check = docs[index].checks.find! { |probe| probe.expected == name }
        link = {targetUri: location[:uri], targetRange: location[:range], targetSelectionRange: location[:range]}
        Matcher.judge(check, JSON.parse([link].to_json), docs).should eq("pass")
        Matcher.judge(check, JSON.parse([local, remote].to_json), docs).should eq("wrong")
        other = index.zero? ? remote : local
        Matcher.judge(check, JSON.parse(other.to_json), docs).should eq("wrong")
      end
    end
  end

  it "accepts whole public declarations and tuple shorthand but rejects the caller's shadow type" do
    docs = privacy_documents
    main, library = docs
    check = main.checks.find! { |probe| probe.expected == "public_method" }
    location = privacy_location(library, "public_method")
    range = location[:range].merge(start: {line: library.labels["public_method"].line, character: 0})
    Matcher.judge(check, JSON.parse(location.merge(range: range).to_json), docs).should eq("pass")

    hover = main.checks.find!(&.expected.starts_with?("Tuple("))
    correct = {contents: "summary : {Int32, String, Symbol}"}
    shadow = {contents: "summary : Tuple(String, String, Symbol)"}
    Matcher.judge(hover, JSON.parse(correct.to_json), docs).should eq("pass")
    Matcher.judge(hover, JSON.parse(shadow.to_json), docs).should eq("wrong")
  end
end
