require "spec"
require "../src/runner"
require "./support/server"

describe Protocol do
  it "checks nested options and hierarchy providers independently" do
    caps = JSON.parse(<<-JSON)
      {"renameProvider":true,"implementationProvider":false,
       "callHierarchyProvider":{},"typeHierarchyProvider":true,
       "semanticTokensProvider":{"range":true,"legend":{}}}
      JSON
    Protocol.supported?(caps, "rename").should be_true
    Protocol.supported?(caps, "prepareRename").should be_false
    Protocol.supported?(caps, "semanticTokens").should be_false
    Protocol.supported?(caps, "implementation").should be_false
    Protocol.supported?(caps, "prepareCallHierarchy").should be_true
    Protocol.supported?(caps, "prepareTypeHierarchy").should be_true
    Protocol.supported?(caps, "declaration").should be_false
  end

  it "sends the advertised request shapes over stdio in check-only mode" do
    File.tempfile("requests") do |log|
      client = Client.new(TestServer.command(log.path), Dir.current)
      caps = JSON.parse(<<-JSON)
        {"workspaceSymbolProvider":true,"documentSymbolProvider":true,
         "inlayHintProvider":{},"selectionRangeProvider":true,
         "semanticTokensProvider":{"full":{},"legend":{"tokenTypes":["class"]}},
         "renameProvider":{"prepareProvider":true},"textDocumentSync":2}
        JSON
      features = %w[workspaceSymbol documentSymbol inlayHint selectionRange semanticTokens prepareRename declaration]
      checks = features.map { |name| Check.new(0, 1, name, "A") }
      doc = Document.new("test.cr", "file:///test.cr", "A\n", checks)
      suite = Suite.new(client, caps, [doc], false, nil)

      begin
        client.initialize_server(Dir.current)
        suite.run(check_only: true)
      ensure
        client.close
      end

      suite.warm.should be_empty
      suite.edits.should be_empty
      suite.counts["unsupported"].should eq(1)
      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      init = messages.first["params"]["capabilities"]
      init["textDocument"]["rename"]["prepareSupport"].as_bool.should be_true
      init["general"]["positionEncodings"][0].should eq("utf-16")
      requests = messages.select(&.["method"]?).to_h { |msg| {msg["method"].as_s, msg["params"]} }
      requests["workspace/symbol"].should eq(JSON.parse(%({"query":"A"})))
      requests["textDocument/documentSymbol"]["position"]?.should be_nil
      requests["textDocument/inlayHint"]["range"]["end"]["line"].should eq(1)
      requests["textDocument/selectionRange"]["positions"][0]["character"].should eq(1)
      requests["textDocument/semanticTokens/full"]["textDocument"]["uri"].should eq(doc.uri)
      requests["textDocument/prepareRename"]["position"]["character"].should eq(1)
      requests.has_key?("textDocument/declaration").should be_false
    end
  end

  it "rejects invalid operators, indices, severities and nonlocal document ranges" do
    ["declaration.typo: a", "signatureHelp.activeParameter: -1", "diagnostic: severe",
     "foldingRange: a, b", "prepareRename.empty: false"].each do |marker|
      expect_raises(Exception, /a.cr:2/) { Fixture.new("a.cr", "a\n# @0 #{marker}") }
    end

    file = Fixture.new("a.cr", "a\n# @0 documentHighlight: b")
    other = Fixture.new("b.cr", "b\n# @0 label: b")
    expect_raises(Exception, /local label/) { Project.new("test", [file, other]).validate }
  end
end
