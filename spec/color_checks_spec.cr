require "spec"
require "../src/runner"
require "./support/server"

describe ColorChecks do
  it "checks color ranges and asks for new presentations with UTF-16 coordinates over stdio" do
    File.tempfile("colors") do |log|
      client = Client.new(ItemServer.command(log.path), Dir.current)
      path = "fixtures/protocol/colors.cr"
      file = Fixture.new(path, File.read(path))
      doc = Document.new(path, "file:///colors.cr", file.text, file.checks, file.labels, file.edit, file.after_checks)
      caps = JSON.parse(%({"colorProvider":{},"textDocumentSync":1}))
      begin
        suite = Suite.new(client, caps, [doc], false, nil)
        suite.run(check_only: true)
        suite.counts.should eq({"pass" => 5})
        suite.freshness.map(&.first_status).should eq(["pass", "pass"])
      ensure
        client.close
      end

      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      requests = messages.select { |msg| msg["method"]? == "textDocument/colorPresentation" }
      requests.first["params"]["range"]["start"]["character"].should eq(10)
      requests.first["params"]["range"]["end"]["character"].should eq(19)
      params = requests.last["params"]
      params["range"]["start"]["character"].should eq(18)
      params["range"]["end"]["character"].should eq(27)
      params["color"]["alpha"].as_f.should be_close(128 / 255.0, 0.00001)
      WireModel.new.valid?("textDocument/colorPresentation", "params", params).should be_true
    end
  end

  it "gates both requests on colorProvider and rejects invalid markers" do
    %w[documentColor colorPresentation].each do |feature|
      Protocol.supported?(JSON.parse(%({"colorProvider":true})), feature).should be_true
      Protocol.supported?(JSON.parse(%({"colorProvider":false})), feature).should be_false
      Protocol.supported?(JSON.parse("{}"), feature).should be_false
      expect_raises(Exception, /hex literal/) do
        Check.new(0, 0, feature, "#ff00ff").validate("not a color")
      end
      expect_raises(Exception, /hex literal/) do
        Check.new(0, 0, feature, "#zzzzzz").validate("#abc")
      end
    end
  end

  it "requires the correct span and all four bounded channels" do
    check = Check.new(0, 1, "documentColor", "#ff0000")
    doc = Document.new("a", "file:///a", "\"#f00\"", [check])
    range = {start: {line: 0, character: 1}, end: {line: 0, character: 5}}
    color = {red: 1.0, green: 0, blue: 0, alpha: 1.0}
    [color.merge(alpha: 0), color.merge(red: 1.001), color.merge(green: 0.1)].each do |bad|
      result = JSON.parse([{range: range, color: bad}].to_json)
      Matcher.judge(check, result, [doc]).should eq("wrong")
    end
    wrong = range.merge(end: {line: 0, character: 4})
    Matcher.judge(check, JSON.parse([{range: wrong, color: color}].to_json), [doc]).should eq("wrong")
    Matcher.judge(check, JSON.parse("[]"), [doc]).should eq("missing")
  end

  it "uses the applied edit over the label and rejects collateral changes or stale values" do
    doc = Document.new("a", "file:///a", "x = \"#abc\"\n", [] of Check)
    doc.change(true)
    check = Check.new(1, 5, "colorPresentation", "#ff0000")
    range = {start: {line: 1, character: 5}, end: {line: 1, character: 9}}
    wrong = {label: "#f00", textEdit: {range: range, newText: "#abc"}}
    extra = {range: {start: {line: 1, character: 0}, end: {line: 1, character: 1}}, newText: "y"}
    collateral = {label: "#f00", additionalTextEdits: [extra]}
    Matcher.judge(check, JSON.parse([wrong, collateral].to_json), [doc]).should eq("wrong")
    ["#FF0000FF", "rgb(100% 0% 0%)", "rgba(255,0,0,1)"].each do |label|
      Matcher.judge(check, JSON.parse([wrong, {label: label}].to_json), [doc]).should eq("pass")
    end
  end
end
