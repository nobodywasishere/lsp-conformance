require "json"

module LifecycleServer
  @@index = {} of String => String

  def self.command(log : String, mode : String = "dynamic") : Array(String)
    binary = Process.executable_path || raise "Missing spec executable"
    ["/usr/bin/env", "CONFORMANCE_TEST_SERVER=#{log}", "LIFECYCLE_TEST=#{mode}", binary]
  end

  def self.receive(message : JSON::Any, &) : Nil
    case message["method"]?
    when "initialize"
      yield({id: message["id"], result: {capabilities: capabilities}})
    when "initialized"
      unless ENV["LIFECYCLE_TEST"].in?("silent", "static")
        yield registration
      end
    when "test/revoke"
      yield revoke
      yield({id: message["id"], result: nil})
    when "workspace/willCreateFiles", "workspace/willRenameFiles", "workspace/willDeleteFiles"
      if ENV["LIFECYCLE_TEST"] == "revoke" && message["method"] == "workspace/willCreateFiles"
        yield revoke
      end

      yield proposal(message)
    when "workspace/didCreateFiles", "workspace/didRenameFiles", "workspace/didDeleteFiles"
      update_index(message)
    when "workspace/symbol"
      yield symbols(message)
    when "shutdown"
      yield({id: message["id"], result: nil})
    end
  end

  private def self.capabilities
    options = {filters: [{pattern: {glob: "src/*.cr"}}]}
    case ENV["LIFECYCLE_TEST"]
    when "static"
      {workspaceSymbolProvider: true, workspace: {fileOperations: {didCreate: options, didRename: options, didDelete: options}}}
    when "blind"
      {documentSymbolProvider: true}
    else
      {workspaceSymbolProvider: true, documentSymbolProvider: true}
    end
  end

  private def self.revoke
    items = [{id: "create", method: "workspace/didCreateFiles"}]
    {id: 91, method: "client/unregisterCapability", params: {unregisterations: items}}
  end

  private def self.proposal(message)
    file = message["params"]["files"][0]
    uri = (file["uri"]? || file["oldUri"]).as_s
    exists = File.exists?(URI.decode(URI.parse(uri).path))
    if exists == (message["method"] == "workspace/willCreateFiles")
      return {id: message["id"], error: {code: -32602, message: "Wrong event order"}}
    end

    case message["method"]
    when "workspace/willCreateFiles" then {id: message["id"], result: nil}
    when "workspace/willRenameFiles" then {id: message["id"], result: {documentChanges: [] of String}}
    else                                  {id: message["id"], result: {changes: {uri => [] of String}}}
    end
  end

  private def self.update_index(message)
    file = message["params"]["files"][0]
    uri = (file["uri"]? || file["oldUri"]).as_s
    path = URI.decode(URI.parse(uri).path)
    case message["method"]
    when "workspace/didCreateFiles"
      @@index[uri] = File.read_lines(path).first.lchop("class ")
    when "workspace/didRenameFiles"
      target = file["newUri"].as_s
      if @@index.has_key?(uri) && !File.exists?(path) && File.exists?(URI.decode(URI.parse(target).path))
        @@index[target] = @@index[uri]
        unless ENV["LIFECYCLE_TEST"] == "stale"
          @@index.delete(uri)
        end
      end
    when "workspace/didDeleteFiles"
      unless File.exists?(path) || ENV["LIFECYCLE_TEST"] == "stale"
        @@index.delete(uri)
      end
    end
  end

  private def self.symbols(message)
    matches = @@index.map { |uri, name| {name: "::#{name}", kind: 5, location: {uri: uri}} }
    matches << {name: "Unrelated", kind: 5, location: {uri: "file:///other.cr"}}
    {id: message["id"], result: matches}
  end

  private def self.registration
    files = {filters: [{pattern: {glob: "**/*.cr"}}]}
    book = {notebookSelector: [{notebook: "jupyter-notebook", cells: [{language: "crystal"}]}], save: true}
    items = %w[willCreate didCreate willRename didRename willDelete didDelete].map do |event|
      id = event == "didCreate" ? "create" : event
      {id: id, method: "workspace/#{event}Files", registerOptions: files}
    end
    items = items + [{id: "book", method: "notebookDocument/sync", registerOptions: book}]
    {id: "activate", method: "client/registerCapability", params: {registrations: items}}
  end
end
