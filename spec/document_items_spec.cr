require "spec"
require "../src/runner"
require "./support/server"

private def lens(line : Int32) : NamedTuple
  point = {line: line, character: 0}
  {range: {start: point, end: point}, command: {title: "Run", command: "run"}}
end

describe DocumentItems do
  it "preserves the position and visible label through lazy inlay hint resolution" do
    client = Client.new(ItemServer.command, Dir.current)
    begin
      caps = JSON.parse(%({"inlayHintProvider":{"resolveProvider":true}}))
      check = Check.new(0, 5, "inlayHint.type", "Int32")
      doc = Document.new("a", "file:///a", "price = 42\n", [check])
      suite = Suite.new(client, caps, [doc], false, nil)
      suite.run(check_only: true)
      suite.counts.should eq({"pass" => 1})
      suite.features["inlayHint/resolve"].should eq({"pass" => 1})
    ensure
      client.close
    end
  end

  it "accepts line anchors and rejects empty or misplaced lens commands" do
    check = Check.new(1, 4, "codeLens", "actionable")
    range = {start: {line: 1, character: 0}, end: {line: 1, character: 0}}
    valid = {range: range, command: {title: "3 references", command: "any.provider"}}
    result = JSON.parse([valid].to_json)
    Matcher.judge(check, result, [] of Document).should eq("pass")
    Matcher.judge(Check.new(0, 4, "codeLens", "actionable"), result, [] of Document).should eq("wrong")
    invalid = valid.merge(command: {title: "Run", command: "  "})
    Matcher.judge(check, JSON.parse([invalid].to_json), [] of Document).should eq("wrong")
  end

  it "rejects lenses scattered over blank lines, comments and closing delimiters" do
    doc = Document.new("a.cr", "file:///a", "def f\n  1\nend\n\n# note", [] of Check)
    check = Check.new(0, 0, "codeLens", "actionable")

    Matcher.judge(check, JSON.parse([lens(0), lens(1)].to_json), [doc], doc).should eq("pass")
    [2, 3, 4].each do |line|
      Matcher.judge(check, JSON.parse([lens(0), lens(line)].to_json), [doc], doc).should eq("wrong")
    end
  end

  it "scores eager and lazy outcomes once, returning only marked unresolved items over stdio" do
    File.tempfile("items") do |log|
      client = Client.new(ItemServer.command(log.path), Dir.current)
      caps = JSON.parse(%({"textDocumentSync":2,"codeLensProvider":{"resolveProvider":true},"documentLinkProvider":{"resolveProvider":true}}))
      projects = Project.load_all.select(&.name.in?("links", "lenses"))
      projects.size.should eq(2)
      report = Report.new(check_only: true)

      begin
        projects.each do |project|
          docs = project.files.map do |file|
            uri = Client.file_uri("/" + file.path.lchop("fixtures/projects/#{project.name}/"))
            Document.new(file.path, uri, file.text, file.checks, file.labels, file.edit, file.after_checks)
          end
          suite = Suite.new(client, caps, docs, true, nil)
          suite.run(check_only: true)
          suite.counts.should eq({"pass" => 2})
          if project.name == "links"
            suite.freshness.map(&.first_status).should eq(["pass", "pass"])
          end
          report.add("mock", suite, 0.0, 0, 0)
        end
      ensure
        client.close
      end

      output = IO::Memory.new
      report.print(output)
      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      %w[codeLens documentLink].each do |name|
        output.to_s.should contain("| #{name}/resolve | 1/1 |")
        output.to_s.should contain("| textDocument/#{name} | 2/2 |")
        expected = name == "documentLink" ? 4 : 1
        messages.count { |msg| msg["method"]? == "#{name}/resolve" }.should eq(expected)
      end
      messages.any? { |msg| msg["method"]? == "workspace/executeCommand" }.should be_false
    end
  end

  it "gates resolution separately and rejects incomplete items" do
    client = Client.new(ItemServer.command, Dir.current)
    begin
      check = Check.new(4, 2, "codeLens", "actionable")
      doc = Document.new("a", "file:///a", "", [check])
      caps = JSON.parse(%({"codeLensProvider":{"resolveProvider":false}}))
      suite = Suite.new(client, caps, [doc], false, nil)
      suite.run(check_only: true)
      suite.counts.should eq({"wrong" => 1})
      suite.features.has_key?("codeLens/resolve").should be_false
      Protocol.supported?(JSON.parse("{}"), "documentLink").should be_false
    ensure
      client.close
    end
  end

  it "requires a matching URI and source span even for similar filenames" do
    check = Check.new(0, 10, "documentLink", "dest")
    target = Document.new("a", "file:///lib/a.cr", "A", [] of Check, {"dest" => Label.new(0, 0, 1)})
    range = {start: {line: 0, character: 8}, end: {line: 0, character: 15}}
    %w[file:///other/a.cr file://remote/lib/a.cr https://example.org/lib/a.cr].each do |uri|
      result = JSON.parse([{range: range, target: uri}].to_json)
      Matcher.judge(check, result, [target]).should eq("wrong")
    end

    result = JSON.parse([{range: range, target: "file:///lib/a.cr"}].to_json)
    Matcher.judge(Check.new(0, 15, "documentLink", "dest"), result, [target]).should eq("wrong")
    Matcher.judge(check, result, [target]).should eq("pass")
  end
end
