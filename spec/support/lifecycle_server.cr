require "json"

module LifecycleServer
  def self.command(log : String, mode : String = "dynamic") : Array(String)
    binary = Process.executable_path || raise "Missing spec executable"
    ["/usr/bin/env", "CONFORMANCE_TEST_SERVER=#{log}", "LIFECYCLE_TEST=#{mode}", binary]
  end

  def self.receive(message : JSON::Any, &) : Nil
    case message["method"]?
    when "initialize"
      yield({id: message["id"], result: {capabilities: {workspaceSymbolProvider: true, documentSymbolProvider: true}}})
    when "initialized"
      if ENV["LIFECYCLE_TEST"] != "silent"
        yield registration
      end
    when "test/revoke"
      items = [{id: "create", method: "workspace/didCreateFiles"}]
      yield({id: 91, method: "client/unregisterCapability", params: {unregisterations: items}})
      yield({id: message["id"], result: nil})
    when "shutdown"
      yield({id: message["id"], result: nil})
    end
  end

  private def self.registration
    files = {filters: [{pattern: {glob: "**/*.cr"}}]}
    book = {notebookSelector: [{notebook: "jupyter-notebook", cells: [{language: "crystal"}]}], save: true}
    items = [
      {id: "create", method: "workspace/didCreateFiles", registerOptions: files},
      {id: "book", method: "notebookDocument/sync", registerOptions: book},
    ]
    {id: "activate", method: "client/registerCapability", params: {registrations: items}}
  end
end
