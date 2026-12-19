require "json"

module LifecycleServer
  @@index = {} of String => String

  def self.command(log : String, mode : String = "dynamic") : Array(String)
    binary = Process.executable_path || raise "Missing spec executable"
    ["/usr/bin/env", "CONFORMANCE_TEST_SERVER=#{log}", "LIFECYCLE_TEST=#{mode}", binary]
  end

  def self.receive(message : JSON::Any, &) : Nil
    if message["method"]?.try(&.as_s.starts_with?("notebookDocument/"))
      notebook(message["method"].as_s, message["params"])
      return
    end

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
      if revoke_before_create?(message)
        yield revoke
      end

      yield proposal(message)
    when "workspace/didCreateFiles", "workspace/didRenameFiles", "workspace/didDeleteFiles"
      update_index(message)
    when "workspace/symbol"
      yield symbols(message)
    when "textDocument/documentSymbol"
      yield outline(message)
    when "shutdown"
      yield({id: message["id"], result: nil})
    end
  end

  private def self.revoke_before_create?(message)
    ENV["LIFECYCLE_TEST"] == "revoke" && message["method"] == "workspace/willCreateFiles"
  end

  private def self.capabilities
    options = {filters: [{pattern: {glob: "src/*.cr"}}]}
    case ENV["LIFECYCLE_TEST"]
    when "static"
      {workspaceSymbolProvider: true, workspace: {fileOperations: {didCreate: options, didRename: options, didDelete: options}}}
    when "blind"
      {documentSymbolProvider: true}
    when "index"
      {workspaceSymbolProvider: true}
    else
      {workspaceSymbolProvider: true, documentSymbolProvider: true}
    end
  end

  private def self.notebook(method, params)
    case method
    when "notebookDocument/didOpen"
      params["cellTextDocuments"].as_a.each { |item| open_cell(item) }
    when "notebookDocument/didChange"
      change_cells(params["change"]["cells"])
    when "notebookDocument/didSave"
      path = URI.decode(URI.parse(params["notebookDocument"]["uri"].as_s).path)
      text = JSON.parse(File.read(path))["cells"][0]["source"].as_s
      unless @@index.has_value?(text.lines.first.lchop("class "))
        @@index.clear
      end
    when "notebookDocument/didClose"
      unless ENV["LIFECYCLE_TEST"] == "stale"
        params["cellTextDocuments"].as_a.each { |item| @@index.delete(item["uri"].as_s) }
      end
    end
  end

  private def self.open_cell(item)
    @@index[item["uri"].as_s] = item["text"].as_s.lines.first.lchop("class ")
  end

  private def self.change_cells(cells)
    if changes = cells["textContent"]?
      unless ENV["LIFECYCLE_TEST"] == "stale-text"
        changes.as_a.each do |content|
          uri = content["document"]["uri"].as_s
          @@index[uri] = content["changes"][0]["text"].as_s.lines.first.lchop("class ")
        end
      end
    else
      delta = cells["structure"]
      delta["didOpen"]?.try(&.as_a.each { |item| open_cell(item) })
      unless ENV["LIFECYCLE_TEST"] == "stale"
        delta["didClose"]?.try(&.as_a.each { |item| @@index.delete(item["uri"].as_s) })
      end
    end
  end

  private def self.outline(message)
    uri = message["params"]["textDocument"]["uri"].as_s
    name = @@index[uri]? || "Missing"
    range = {start: {line: 0, character: 6}, end: {line: 0, character: 6 + name.size}}
    if uri.ends_with?("cell-2.cr")
      item = {name: name, kind: 5, location: {uri: uri, range: range}}
      return {id: message["id"], result: [item]}
    end

    child = {name: name, kind: 5, range: range, selectionRange: range}
    parent = {name: "Cell", kind: 2, range: range, selectionRange: range, children: [child]}
    {id: message["id"], result: [parent]}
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
    book = {notebookSelector: [{notebook: "jupyter-notebook", cells: [{language: "crystal"}]}], save: ENV["LIFECYCLE_TEST"] != "index"}
    items = %w[willCreate didCreate willRename didRename willDelete didDelete].map do |event|
      id = event == "didCreate" ? "create" : event
      {id: id, method: "workspace/#{event}Files", registerOptions: files}
    end
    items = items + [{id: "book", method: "notebookDocument/sync", registerOptions: book}]
    {id: "activate", method: "client/registerCapability", params: {registrations: items}}
  end
end
