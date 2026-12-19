require "uri"

module FolderServer
  @@index = {} of String => String

  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["LIFECYCLE_TEST"].lchop("folders-")
    case message["method"]?
    when "initialize"
      index(message["params"]["workspaceFolders"][0])
      yield({id: message["id"], result: {capabilities: capabilities(mode)}})
    when "initialized"
      if mode == "dynamic"
        registration = {id: "roots", method: "workspace/didChangeWorkspaceFolders"}
        yield({id: "activate", method: "client/registerCapability", params: {registrations: [registration]}})
      end
      yield folder_query("initial")
    when "workspace/didChangeWorkspaceFolders"
      event = message["params"]["event"]
      if added = event["added"].as_a.first?
        add(added, mode)
        yield folder_query("added")
        if mode == "revoke"
          item = {id: "roots", method: "workspace/didChangeWorkspaceFolders"}
          yield({id: "revoke", method: "client/unregisterCapability", params: {unregisterations: [item]}})
        end
      else
        remove(event["removed"][0], mode)
        yield folder_query("removed")
      end
    when "workspace/symbol"
      yield({id: message["id"], result: symbols(message["params"]["query"].as_s)})
    when "shutdown"
      yield({id: message["id"], result: nil})
    end
  end

  private def self.capabilities(mode)
    notifications = case mode
                    when "dynamic", "off" then false
                    when "revoke", "id"   then "roots"
                    else                       true
                    end
    options = {supported: mode != "unsupported", changeNotifications: notifications}
    {workspaceSymbolProvider: mode != "blind", workspace: {workspaceFolders: options}}
  end

  private def self.folder_query(phase)
    {method: "workspace/workspaceFolders", id: phase, params: nil}
  end

  private def self.index(folder)
    uri = folder["uri"].as_s + "/inventory.cr"
    path = URI.decode(URI.parse(uri).path)
    @@index[uri] = File.read_lines(path).first.lchop("class ")
  end

  private def self.add(folder, mode)
    if mode == "ignored"
      return
    end

    if mode == "replace"
      @@index.clear
    end
    index(folder)
  end

  private def self.remove(folder, mode)
    uri = folder["uri"].as_s + "/inventory.cr"
    unless File.file?(URI.decode(URI.parse(uri).path))
      raise "Folder removal must leave the source on disk"
    end

    case mode
    when "stale" then return
    when "clear" then @@index.clear
    else              @@index.delete(uri)
    end
  end

  private def self.symbols(query)
    # Return a fuzzy match alongside the exact result. Exercise both
    # WorkspaceSymbol and SymbolInformation, including escaped local URIs.
    matches = [JSON.parse({name: "#{query}Extra", kind: 5, location: {uri: "file:///other.cr"}}.to_json)]
    @@index.each do |uri, name|
      unless name == query
        next
      end

      if uri.includes?("%20")
        range = {start: {line: 0, character: 6}, end: {line: 0, character: 6 + name.size}}
        location = {uri: uri.sub("file:///", "file://localhost/"), range: range}
        matches << JSON.parse({name: "::#{name}", kind: 5, location: location}.to_json)
      else
        matches << JSON.parse({name: name, kind: 5, location: {uri: uri}}.to_json)
      end
    end
    matches
  end
end
