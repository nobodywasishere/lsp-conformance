require "spec"
require "../src/registrations"
require "./support/server"

describe Registrations do
  it "checks relative watcher globs, bitmasks and revocation" do
    registry = Registrations.new("/project")
    glob = {baseUri: {name: "src", uri: "file:///project/src"}, pattern: "*.cr"}
    options = {watchers: [{globPattern: glob, kind: 5}]}
    item = {id: "watch", method: Registrations::WATCH, registerOptions: options}
    registry.update(Registrations::REGISTER, JSON.parse({registrations: [item]}.to_json)).should be_true
    registry.watched?("/project/src/file.cr", 1).should be_true
    registry.watched?("/project/src/file.cr", 2).should be_false
    registry.watched?("/project/src/file.cr", 4).should be_true
    registry.watched?("/project/other/file.cr", 4).should be_false
    registry.update(Registrations::UNREGISTER, JSON.parse({unregisterations: [item]}.to_json)).should be_true
    registry.watched?("/project/src/file.cr", 1).should be_false
  end

  it "acknowledges dynamic requests between messages and during an outstanding client request" do
    File.tempfile("registry") do |log|
      client = Client.new(LifecycleServer.command(log.path), Dir.current)
      registry = Registrations.new(Dir.current)
      client.registrations = registry
      begin
        client.initialize_server(Dir.current)
        client.notify("initialized", {} of String => String)
        client.dispatch_pending(100.milliseconds)
        registry.file?("didCreate", File.join(Dir.current, "a.cr")).should be_true
        client.request("test/revoke", nil)
        registry.file?("didCreate", File.join(Dir.current, "a.cr")).should be_false
        registry.notebook?("/a.ipynb", "jupyter-notebook", save: true).should be_true
      ensure
        client.close
      end

      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      caps = messages.first["params"]["capabilities"]
      caps["workspace"]["fileOperations"]["dynamicRegistration"].as_bool.should be_true
      caps["notebookDocument"]["synchronization"]["dynamicRegistration"].as_bool.should be_true
      replies = messages.select(&.["result"]?)
      replies.map(&.["id"]).should eq(["activate", 91])
      replies.all?(&.["result"].raw.nil?).should be_true
    end
  end

  it "keeps static and dynamic file filters independent and rolls back invalid batches" do
    registry = Registrations.new("/project")
    options = {filters: [{scheme: "file", pattern: {glob: "src/**/*.{cr,rb}", matches: "file", options: {ignoreCase: true}}}]}
    entry = {id: "create", method: "workspace/didCreateFiles", registerOptions: options}
    registry.capabilities = JSON.parse({workspace: {fileOperations: {didDelete: options}}}.to_json)
    registry.file?("didDelete", "/project/src/x.CR").should be_true
    registry.file?("didCreate", "/project/src/x.cr").should be_false
    duplicate = JSON.parse({registrations: [entry, entry]}.to_json)
    registry.update(Registrations::REGISTER, duplicate).should be_false
    registry.file?("didCreate", "/project/src/x.cr").should be_false
    registry.update(Registrations::REGISTER, JSON.parse({registrations: [entry]}.to_json)).should be_true
    registry.file?("didCreate", "/project/src/deep/F.CR").should be_true
    registry.file?("didCreate", "/project/test/F.CR").should be_false

    wrong = {id: "create", method: "workspace/didDeleteFiles"}
    registry.update(Registrations::UNREGISTER, JSON.parse({unregisterations: [wrong]}.to_json)).should be_false
    registry.file?("didCreate", "/project/src/x.cr").should be_true
    registry.update(Registrations::UNREGISTER, JSON.parse({unregisterations: [entry]}.to_json)).should be_true
    registry.file?("didCreate", "/project/src/x.cr").should be_false
    registry.file?("didDelete", "/project/src/x.cr").should be_true
  end

  it "ignores folder and foreign scheme registrations and rejects unsupported options" do
    registry = Registrations.new("/project")
    filters = [{scheme: "untitled", pattern: {glob: "**"}}, {pattern: {glob: "**", matches: "folder"}}]
    registry.capabilities = JSON.parse({workspace: {fileOperations: {didRename: {filters: filters}}}}.to_json)
    registry.file?("didRename", "/project/src/x.cr").should be_false
    invalid = {id: "bad", method: "workspace/didCreateFiles", registerOptions: {} of String => String}
    registry.update(Registrations::REGISTER, JSON.parse({registrations: [invalid]}.to_json)).should be_false
    registry.rejected[Registrations::REGISTER].should eq(1)
  end

  it "matches notebook type, cell language, URI scheme, relative pattern and save support" do
    registry = Registrations.new("/project")
    pattern = {baseUri: "file:///project", pattern: "demo/*.ipynb"}
    notebook = {scheme: "file", notebookType: "jupyter-notebook", pattern: pattern}
    selector = {notebook: notebook, cells: [{language: "crystal"}]}
    options = {notebookSelector: [selector]}
    registry.capabilities = JSON.parse({notebookDocumentSync: options}.to_json)
    path = "/project/demo/example.ipynb"
    registry.notebook?(path, "jupyter-notebook").should be_true
    registry.notebook?(path, "other").should be_false
    registry.notebook?(path, "jupyter-notebook", save: true).should be_false
    registry.notebook?("/project/other/a.ipynb", "jupyter-notebook").should be_false
    cells = [{language: "ruby"}]
    registry.capabilities = JSON.parse({notebookDocumentSync: {notebookSelector: [{cells: cells}]}}.to_json)
    registry.notebook?(path, "jupyter-notebook").should be_false
  end
end
