require "../../src/text_edits"

module BehaviorServer
  @@buffers = {} of String => String
  @@hovered = Set(String).new

  def self.receive(message : JSON::Any, mode : String, &) : Nil
    id = message["id"]?
    params = message["params"]?
    uri = params.try(&.as_h?).try(&.["textDocument"]?).try(&.["uri"].as_s)

    case message["method"]?
    when "initialize"
      sync = {openClose: mode != "closed", change: mode == "full" ? 1 : 2}
      caps = {textDocumentSync: sync, hoverProvider: true, definitionProvider: true,
              referencesProvider: true, renameProvider: true}
      yield({id: id, result: {capabilities: caps}})
    when "initialized"
      progress(mode) { |event| yield event }
    when "shutdown"
      yield({id: id, result: nil})
    when "textDocument/didOpen"
      @@buffers[uri.as(String)] = message["params"]["textDocument"]["text"].as_s
    when "textDocument/didChange"
      change(uri.as(String), message["params"]["contentChanges"][0])
    when "textDocument/hover"
      yield({id: id, result: hover(uri.as(String), mode)})
      if mode == "blocked-callback"
        # Echoing this ID fills the pipe while the server stops reading.
        yield({id: "x" * 500_000, method: "test/unsupported"})
        sleep 15.seconds
      end
    when "textDocument/definition", "textDocument/references", "textDocument/rename"
      yield({id: id, result: navigation(uri.as(String), message, mode)})
    end
  end

  private def self.progress(mode : String, &) : Nil
    if mode == "progress-queued"
      yield({method: "window/logMessage", params: {type: 3, message: "indexing"}})
    end

    if mode.starts_with?("progress")
      yield({id: "work", method: "window/workDoneProgress/create", params: {token: "index"}})
      yield({method: "$/progress", params: {token: "index", value: {kind: "begin", title: "Loading", cancellable: true}}})
      if mode == "progress-end"
        sleep 100.milliseconds
        yield({method: "$/progress", params: {token: "index", value: {kind: "end"}}})
      end
    end
  end

  private def self.change(uri, change)
    text = change["text"]
    if range = change["range"]?
      edit = JSON.parse({range: range, newText: text}.to_json)
      @@buffers[uri] = TextEdits.apply(@@buffers[uri], [edit]) || raise "Invalid incremental edit"
    else
      @@buffers[uri] = text.as_s
    end
  end

  private def self.hover(uri, mode)
    text = @@buffers[uri]
    type = case File.basename(uri)
           when "specialization.cr"
             if !@@hovered.includes?(uri) && mode == "slow"
               @@hovered << uri
               return
             end
             changed = text.includes?("IndexSlot(String)")
             if mode == "stale" && File.read("specialization.cr") != text
               changed = false
             end
             changed ? "Array(String)" : "Array(Int32)"
           when "nilable_shorthand.cr"
             "Int32?"
           else
             "Int32"
           end
    {contents: "value : #{type}"}
  end

  private def self.navigation(uri, message, mode)
    text = @@buffers[uri]
    name = text.includes?("credit_total") ? "credit_total" : "amount"
    lines = text.lines
    declaration = lines.index!("#{name} = 42")
    use = lines.index!("puts #{name}")
    locations = [{declaration, 0}, {use, 5}].map do |line, column|
      {uri: uri, range: {start: {line: line, character: column}, end: {line: line, character: column + name.size}}}
    end

    cursor = message["params"]["position"]
    case message["method"]
    when "textDocument/rename"
      edits = locations.map { |site| {range: site[:range], newText: message["params"]["newName"]} }
      if mode == "partial"
        edits.pop
      end
      {changes: {uri => edits}}
    when "textDocument/definition"
      if cursor["line"] == use && cursor["character"].as_i.in?(5...(5 + name.size)) &&
         !(mode == "unstable" && cursor["character"] == 8)
        locations.first
      end
    else
      if mode == "leak"
        locations << {uri: uri, range: {start: {line: 2, character: 7}, end: {line: 2, character: 13}}}
      end
      locations
    end
  end
end
