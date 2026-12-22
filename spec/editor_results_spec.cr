require "spec"
require "../src/benchmark"

private def score(key : String, expected : String, response, offset : Int32 = 0) : String
  doc = Document.new("a.cr", "file:///a", "  xy\nend\n", [] of Check,
    {"name" => Label.new(0, 2, 2), "last" => Label.new(1, 0, 3)})

  if offset == 1
    doc.change(true)
  end

  caps = JSON.parse(%({"semanticTokensProvider":{"legend":{"tokenTypes":["method","class"]}}}))
  Matcher.judge(Check.new(offset, 2, key, expected), JSON.parse(response.to_json), [doc], doc, caps)
end

private def hint(label : String) : NamedTuple
  {position: {line: 0, character: 2}, label: label}
end

private def first_line(first : Int32, last : Int32) : NamedTuple
  {start: {line: 0, character: first}, end: {line: 0, character: last}}
end

describe EditorResults do
  it "accepts display parameters on symbols without confusing receiver or suffix" do
    items = [{name: "paint(color : String)"}]
    score("documentSymbol.includes", "paint", items).should eq("pass")
    score("outgoingCalls", "paint", [{to: items.first}]).should eq("pass")
    score("incomingCalls", "paint", [{from: {name: "paint?()"}}]).should eq("wrong")
    score("workspaceSymbol", "paint", [{name: "Brush.paint()"}]).should eq("wrong")
    score("completion.includes", "paint", [{label: "paint(color)"}]).should eq("pass")
  end

  it "matches flat and nested symbols, hierarchy items and workspace queries" do
    symbols = [{name: "Outer", children: [{name: "Inner"}]}]
    score("documentSymbol", "Inner, Outer", symbols).should eq("pass")
    score("documentSymbol.excludes", "Inner", symbols).should eq("wrong")
    score("documentSymbol.includes", "Outer", [{name: "Outer"}]).should eq("pass")

    %w[workspaceSymbol prepareCallHierarchy prepareTypeHierarchy].each do |feature|
      score(feature, "Outer", symbols).should eq("pass")
      score(feature, "Out", symbols).should eq("wrong")
      score(feature, "Outer", nil).should eq("missing")
    end
  end

  it "resolves active overloads and prefers signature-local parameter indices" do
    entry = {label: "join(x, y)", activeParameter: 1, parameters: [{label: "x"}, {label: "y"}]}
    help = {signatures: [{label: "other"}, entry], activeSignature: 1, activeParameter: 0}
    score("signatureHelp.activeParameter", "1", help).should eq("pass")
    score("signatureHelp.activeParameter", "0", help).should eq("wrong")
    score("signatureHelp.includes", "join", help).should eq("pass")
    score("signatureHelp.includes", "other", help).should eq("wrong")
    score("signatureHelp.empty", "true", {signatures: [] of String}).should eq("pass")
    score("signatureHelp.activeParameter", "0", {signatures: [{label: "x()"}]}).should eq("missing")
  end

  it "identifies the active parameter by name in any list the server chooses" do
    signature = "issue(for visitor : String, *, days : Int32 = limit)"
    omitted = {signatures: [{label: signature, parameters: [{label: "for visitor : String"}, {label: "days : Int32 = limit"}]}], activeParameter: 1}
    separator = {signatures: [{label: signature, parameters: [{label: "for visitor"}, {label: "*"}, {label: "days"}]}], activeParameter: 2}
    offsets = {signatures: [{label: signature, parameters: [{label: [6, 26]}, {label: [31, 51]}]}], activeParameter: 1}

    [omitted, separator, offsets].each do |help|
      score("signatureHelp.activeParameter", "days", help).should eq("pass")
      score("signatureHelp.activeParameter", "visitor", help).should eq("wrong")
      score("signatureHelp.activeParameter", "limit", help).should eq("wrong")
    end

    first = {signatures: [{label: signature, parameters: [{label: "for visitor : String"}]}], activeParameter: 9}
    score("signatureHelp.activeParameter", "for", first).should eq("pass")
    invalid = {signatures: [{label: signature, parameters: [{label: [90, 95]}]}]}
    score("signatureHelp.activeParameter", "for", invalid).should eq("wrong")
    none = {signatures: [{label: signature, parameters: [{label: "days"}], activeParameter: -1}]}
    score("signatureHelp.activeParameter", "days", none).should eq("pass")
  end

  it "checks identifier spans, nested selections and folds after a line shift" do
    range = {start: {line: 1, character: 2}, end: {line: 1, character: 4}}
    outer = {start: {line: 1, character: 0}, end: {line: 2, character: 3}}
    score("prepareRename", "name", range, 1).should eq("pass")
    score("prepareRename", "name", {range: range, placeholder: "xy"}, 1).should eq("pass")
    score("prepareRename", "name", {defaultBehavior: true}, 1).should eq("pass")
    score("prepareRename", "last", {defaultBehavior: true}, 1).should eq("wrong")
    score("prepareRename", "name", {defaultBehavior: false}, 1).should eq("wrong")
    score("documentHighlight", "name", [{range: range}], 1).should eq("pass")
    score("documentHighlight", "name", [{range: outer}], 1).should eq("wrong")
    score("selectionRange", "name", [{range: range, parent: {range: outer}}], 1).should eq("pass")
    score("selectionRange", "name", [{range: outer, parent: {range: range}}], 1).should eq("wrong")
    score("foldingRange", "last", [{startLine: 1, endLine: 2}], 1).should eq("pass")
    score("foldingRange", "last", [{startLine: 1, endLine: 2}]).should eq("wrong")
  end

  it "compares whole hint labels only at the requested position" do
    point = {line: 0, character: 2}
    score("inlayHint.type", "Int32", [hint(": Int32")]).should eq("pass")
    parts = [{value: ": "}, {value: "Int32"}]
    score("inlayHint.type", "Int32", [{position: point, label: parts}]).should eq("pass")
    score("inlayHint.type", "Int32", [{position: point, label: parts}], 1).should eq("missing")

    score("inlayHint.type", "Hash(String, Int32)", [hint(": Hash(String, ?)")]).should eq("partial")
    score("inlayHint.type", "Int32", [hint(": Hash(String, Int32)")]).should eq("wrong")
    score("inlayHint.parameter", "hours", [hint("hours:")]).should eq("pass")
    score("inlayHint.parameter", "hours", [hint("office_hours:")]).should eq("wrong")
    score("inlayHint.parameter", "hours", [hint(": Int32"), hint("hours:")]).should eq("pass")
    score("inlayHint.parameter", "hours", %w[a b hours:].map { |label| hint(label) }).should eq("wrong")
  end

  it "matches whole words in signatures" do
    help = {signatures: [{label: "find(invalid : Bool, @id : Int32)"}]}
    score("signatureHelp.includes", "invalid", help).should eq("pass")
    score("signatureHelp.includes", "id", help).should eq("wrong")
    score("signatureHelp.includes", "find(invalid", help).should eq("pass")
  end

  it "requires hierarchy items to select the declaration they name" do
    item = {name: "Box#xy", uri: "file:///a", selectionRange: first_line(2, 4)}
    score("prepareTypeHierarchy", "Box#xy", [item]).should eq("pass")
    score("prepareTypeHierarchy", "Box#xy", [item.merge(selectionRange: first_line(0, 4))]).should eq("pass")
    score("prepareTypeHierarchy", "Box#xy", [item.merge(selectionRange: first_line(3, 4))]).should eq("wrong")
    score("prepareTypeHierarchy", "Box#xy", [item.merge(selectionRange: first_line(90, 92))]).should eq("wrong")
    score("prepareTypeHierarchy", "Box#xy", [item.merge(uri: "file:///other", selectionRange: first_line(0, 2))]).should eq("pass")
  end

  it "rejects competing folds that start on the same line" do
    folds = [{startLine: 0, endLine: 1}, {startLine: 0, endLine: 4}]
    score("foldingRange", "last", folds.first(1)).should eq("pass")
    score("foldingRange", "last", folds).should eq("wrong")
  end

  it "allows a closing end to stay visible without accepting a truncated body" do
    doc = Document.new("a.cr", "file:///a", "def f\n  x\n  y\nend", [] of Check,
      {"finish" => Label.new(3, 0, 3)})
    check = Check.new(0, 0, "foldingRange", "finish")

    [1, 2, 3].each do |last|
      result = JSON.parse([{startLine: 0, endLine: last}].to_json)
      Matcher.judge(check, result, [doc]).should eq(last == 1 ? "wrong" : "pass")
    end
  end

  it "decodes relative token positions against the server legend and rejects malformed data" do
    data = [0, 2, 1, 0, 0, 1, 0, 1, 0, 0, 0, 2, 2, 1, 0]
    score("semanticTokens", "class", {data: data}, 1).should eq("pass")
    score("semanticTokens", "method", {data: data}, 1).should eq("wrong")
    score("semanticTokens", "method", {data: data}).should eq("pass")
    score("semanticTokens", "method", {data: [0, 2, 1, 4, 0]}).should eq("wrong")
    score("semanticTokens", "method", {data: [0, 2]}).should eq("wrong")
  end

  it "matches normalized pull reports by line and severity and rejects unresolved unchanged results" do
    report = {kind: "full", items: [{range: {start: {line: 0, character: 4}}, severity: 1}]}
    score("diagnostic", "error", report).should eq("pass")
    score("diagnostic", "error", report, 1).should eq("wrong")
    score("diagnostic", "warning", report).should eq("wrong")
    score("diagnostic.empty", "true", {kind: "full", items: [] of String}).should eq("pass")
    score("diagnostic.empty", "true", {kind: "unchanged"}).should eq("wrong")
    score("diagnostic.empty", "true", nil).should eq("wrong")
  end

  it "accepts a location or selection link for all navigation methods" do
    range = {start: {line: 0, character: 2}, end: {line: 0, character: 4}}
    %w[declaration typeDefinition implementation].each do |key|
      score(key, "name", {uri: "file:///a", range: range}).should eq("pass")
      score(key, "name", [{targetUri: "file:///a", targetSelectionRange: range}]).should eq("pass")
      score(key, "name", [{uri: "file:///other", range: range}]).should eq("wrong")
      score("#{key}.empty", "true", nil).should eq("pass")
    end
  end
end
