require "spec"
require "../src/runner"
require "./support/server"

describe "Published diagnostics" do
  it "checks error, clear and undo for the correct URI and version without polling requests" do
    with_client do |client|
      path = "fixtures/projects/push/main.cr"
      file = Fixture.new(path, File.read(path))
      doc = Document.new(path, "file:///push.cr", file.text, file.checks, file.labels, file.edit, file.after_checks)
      caps = JSON.parse(%({"textDocumentSync":{"openClose":true,"change":2}}))
      suite = Suite.new(client, caps, [doc], false, nil)
      suite.run
      suite.counts.should eq({"pass" => 1})
      suite.freshness.map(&.first_status).should eq(["pass", "pass"])
      suite.warm_total.should eq(0)
      suite.edit_total.should eq(0)
      client.publication("file:///other.cr", 1, 5.milliseconds)["diagnostics"].as_a.size.should eq(1)
    end
  end

  it "gates on open/close support and never treats silence as a clean report" do
    Protocol.supported?(JSON.parse("{}"), "publishDiagnostics").should be_false
    Protocol.supported?(JSON.parse(%({"textDocumentSync":1})), "publishDiagnostics").should be_true
    with_client do |client|
      expect_raises(Client::RequestTimeout) do
        client.publication("file:///silent.cr", 1, 10.milliseconds)
      end
    end
  end
end
