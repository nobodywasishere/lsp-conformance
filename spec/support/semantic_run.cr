require "spec"
require "../../src/runner"
require "./server"

def semantic_run(mode : String, fixture : String, check_only : Bool = true, &) : Nil
  File.tempfile("semantic-items") do |log|
    project = case fixture
              when "project"                                       then "monikers"
              when "workspace_diagnostics", "document_diagnostics" then fixture
              end
    shared = !project.nil?
    paths = shared ? Dir["fixtures/projects/#{project}/*.cr"].sort : ["fixtures/protocol/#{fixture}.cr"]
    docs = paths.map do |path|
      file = Fixture.new(path, File.read(path))
      Document.new(path, "file:///#{File.basename(path)}", file.text, file.checks, file.labels, file.edit, file.after_checks)
    end
    client = Client.new(SemanticServer.command(mode, log.path), Dir.current)
    begin
      caps = client.initialize_server(Dir.current)
      client.notify("initialized", {} of String => String)
      suite = Suite.new(client, caps, docs, shared, nil)
      suite.run(check_only: check_only)
    ensure
      client.close
    end

    messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
    yield suite, messages
  end
end
