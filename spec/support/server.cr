require "json"
require "../../src/client"
require "./lifecycle_server"
require "./behavior_server"
require "./item_server"
require "./semantic_server"
require "./workspace_diagnostic_server"
require "./document_diagnostic_server"
require "./token_server"
require "./refresh_server"
require "./compliance_server"

# Run the spec executable in server mode so tests exercise the real stdio
# transport without installing a language server or compiling a second binary.
module TestServer
  # Hovers on these lines never answer or end the process.
  SILENT_LINE = 90
  CRASH_LINE  = 91

  # Hovers on this line are empty twice, then settle on a type. On the
  # next line, only the second answer has a type.
  LATE_LINE     = 92
  FLEETING_LINE = 93

  @@hover = "Int32"
  @@hovers = Hash(Int32, Int32).new(0)
  @@pending : String?
  @@cancel_id : JSON::Any?
  @@deferred : JSON::Any?

  def self.command(log : String? = nil) : Array(String)
    binary = Process.executable_path || raise "Missing spec executable"
    ["/usr/bin/env", "CONFORMANCE_TEST_SERVER=#{log}", binary]
  end

  def self.run : Nil
    while header = STDIN.gets
      length = header.lchop("Content-Length: ").to_i
      STDIN.read_line
      message = JSON.parse(STDIN.read_string(length))

      log_message(message)

      if specialized?(message)
        next
      end

      if message["method"]? == "$/cancelRequest" && message["params"]["id"] == @@cancel_id
        send_frame({id: @@cancel_id, error: {code: -32800, message: "Cancelled"}})
        @@cancel_id = nil
      end

      if message["method"]?.in?("textDocument/didOpen", "textDocument/didChange")
        publish(message["params"]["textDocument"])
      end

      if message["method"]? == "textDocument/didChange"
        text = message["params"]["contentChanges"][0]["text"].as_s
        ItemServer.change(text)

        # The freshness spec uses these two replacements. Delay the
        # updated answer until the second hover after each change.
        case text
        when "\"updated\"" then @@pending = "String"
        when "42"          then @@pending = "Int32"
        end
      end

      if message["method"]? && message["id"]?
        respond(message)
      end
    end
  end

  private def self.specialized?(message)
    if message["method"]? == "exit"
      Process.exit(ComplianceServer.exit_code(ENV["COMPLIANCE_TEST"]? || "exit"))
    end

    if fault = ENV["COMPLIANCE_TEST"]?
      ComplianceServer.receive(message, fault) { |reply| send_frame(reply) }
    elsif mode = ENV["BEHAVIOR_TEST"]?
      BehaviorServer.receive(message, mode) { |reply| send_frame(reply) }
    elsif ENV["LIFECYCLE_TEST"]?.try(&.starts_with?("refresh-"))
      RefreshServer.receive(message) { |reply| send_frame(reply) }
    elsif ENV.has_key?("LIFECYCLE_TEST")
      LifecycleServer.receive(message) { |reply| send_frame(reply) }
    elsif ENV["SEMANTIC_TEST"]?.try(&.starts_with?("diagnostics-"))
      WorkspaceDiagnosticServer.receive(message) { |reply| send_frame(reply) }
    elsif ENV["SEMANTIC_TEST"]?.try(&.starts_with?("pull-"))
      DocumentDiagnosticServer.receive(message) { |reply| send_frame(reply) }
    elsif ENV["SEMANTIC_TEST"]?.try(&.starts_with?("tokens-"))
      TokenServer.receive(message) { |reply| send_frame(reply) }
    elsif ENV.has_key?("SEMANTIC_TEST")
      if message["id"]?
        send_frame({id: message["id"], result: SemanticServer.result(message)})
      end
    else
      return false
    end

    true
  end

  private def self.log_message(message)
    if path = ENV["CONFORMANCE_TEST_SERVER"].presence
      File.open(path, "a") do |file|
        file.puts message.to_json
      end
    end
  end

  private def self.publish(document)
    uri = document["uri"].as_s
    if uri.ends_with?("/settling.cr")
      publish_late(uri)
      return
    end

    unless uri.ends_with?("/push.cr")
      return
    end

    version = document["version"].as_i
    range = {start: {line: 0, character: 19}, end: {line: 0, character: 26}}
    errors = [{range: range, severity: 1, message: "Expected an integer"}]
    diagnostics = version.even? ? errors.first(0) : errors
    method = "textDocument/publishDiagnostics"
    send_frame({method: method, params: {uri: "file:///other.cr", diagnostics: errors}})
    send_frame({method: method, params: {uri: uri, version: version - 1, diagnostics: errors}})
    if version == 2
      send_frame({method: method, params: {uri: uri, diagnostics: diagnostics}})
    else
      send_frame({method: method, params: {uri: uri, version: version, diagnostics: diagnostics}})
    end
  end

  # Report a clean file before the analysis finds its error.
  private def self.publish_late(uri)
    method = "textDocument/publishDiagnostics"
    send_frame({method: method, params: {uri: uri, version: nil, diagnostics: [] of String}})
    sleep 100.milliseconds
    range = {start: {line: 0, character: 0}, end: {line: 0, character: 2}}
    send_frame({method: method, params: {uri: uri, diagnostics: [{range: range, severity: 1, message: "Late"}]}})
  end

  private def self.respond(message)
    id = message["id"]

    case message["method"].as_s
    when "initialize"
      log_manifest

      send_frame({method: "window/logMessage", params: {type: 3, message: "ready"}})
      send_frame({id: "callback", method: "test/unsupported"})
      send_frame({id: id, result: {capabilities: capabilities}})
    when "test/echo"
      send_frame({id: id, result: message["params"]})
    when "test/ignore"
      return
    when "textDocument/prepareCallHierarchy"
      send_frame({id: id, result: [{name: "root", data: {opaque: 123}}]})
    when "callHierarchy/outgoingCalls"
      token = message["params"]["item"]["data"]["opaque"]
      send_frame({id: id, result: [{to: {name: "leaf#{token}"}}]})
    when "textDocument/semanticTokens/full"
      send_frame({id: id, result: {resultId: "original", data: [0, 2, 5, 0, 0]}})
    when "textDocument/semanticTokens/full/delta"
      if message["params"]["previousResultId"] == "original"
        send_frame({id: id, result: {edits: [{start: 3, deleteCount: 1, data: [1]}]}})
      else
        send_frame({id: id, error: {code: -32602, message: "Missing previous result"}})
      end
    when "textDocument/hover"
      hover(message, id)
    when "shutdown"
      send_frame({id: id, result: nil})
    else
      wire_response(message, id)
    end
  end

  private def self.hover(message, id)
    case message["params"]["position"]["line"]
    when SILENT_LINE then return
    when CRASH_LINE  then Process.exit(1)
    when LATE_LINE, FLEETING_LINE
      line = message["params"]["position"]["line"].as_i
      count = @@hovers[line] += 1
      if line == LATE_LINE ? count < 3 : count != 2
        send_frame({id: id, result: nil})
        return
      end
    end

    send_frame({id: id, result: {contents: "value : #{@@hover}"}})

    if pending = @@pending
      @@hover = pending
      @@pending = nil
    end
  end

  private def self.capabilities
    if File.exists?("wire-test")
      return {hoverProvider: true, textDocumentSync: {openClose: true, save: true, willSave: true},
              completionProvider: {resolveProvider: true}, definitionProvider: true,
              codeLensProvider: {resolveProvider: true}, documentFormattingProvider: true}
    end

    {hoverProvider: true, textDocumentSync: 2}
  end

  private def self.wire_response(message, id)
    if ItemServer.handles?(message["method"].as_s)
      send_frame({id: id, result: ItemServer.result(message)})
      return
    end

    case message["method"]
    when "textDocument/diagnostic"
      range = {start: {line: 1, character: 5}, end: {line: 1, character: 12}}
      item = {range: range, message: "Unknown local", data: {ticket: 42}}
      send_frame({id: id, result: {kind: "full", items: [item]}})
    when "textDocument/codeAction"
      diagnostic = message["params"]["context"]["diagnostics"].as_a.first?
      if diagnostic
        send_frame({id: id, result: [{title: "Repair", data: diagnostic["data"]}]})
      else
        send_frame({id: id, result: nil})
      end
    when "codeAction/resolve"
      if message["params"]["data"]["ticket"] == 42
        point = {line: 1, character: 8}
        change = {range: {start: point, end: point}, newText: "e"}
        edit = {changes: {"file:///main.cr" => [change]}}
        send_frame({id: id, result: {title: "Repair", edit: edit}})
      end
    when "textDocument/completion"
      if message["params"]["position"]["line"] == LATE_LINE
        incomplete = (@@hovers[LATE_LINE] += 1) < 3
        send_frame({id: id, result: {isIncomplete: incomplete, items: [{label: "paint"}]}})
        return
      end

      send_frame({id: id, result: {isIncomplete: false, itemDefaults: {data: [42]}, items: [{label: "paint"}]}})
    when "completionItem/resolve"
      send_frame({id: id, result: message["params"]})
    when "textDocument/codeLens"
      send_frame({id: id, result: [] of String})
    when "textDocument/definition"
      send_frame({id: id, result: {uri: "missing-range"}})
    else
      test_method(message["method"], id)
    end
  end

  private def self.test_method(method, id)
    case method
    when "test/defer"
      @@deferred = id
    when "test/release"
      send_frame({id: "callback", method: "test/unsupported"})
      send_frame({id: id, result: "second"})
      send_frame({id: @@deferred, result: "first"})
    when "test/cancellable"
      @@cancel_id = id
    else
      unknown_method(id)
    end
  end

  private def self.unknown_method(id)
    if File.exists?("unknown-success")
      send_frame({id: id, result: nil})
    else
      send_frame({id: id, error: {code: -32601, message: "Unknown method"}})
    end
  end

  private def self.log_manifest
    if File.file?("shard.yml")
      STDERR.puts File.read("shard.yml")
    else
      STDERR.puts "shard.yml not found"
    end
  end

  private def self.send_frame(payload)
    body = payload.merge(jsonrpc: "2.0").to_json

    STDOUT << "Content-Type: application/vscode-jsonrpc; charset=utf-8\r\n"
    STDOUT << "content-length: #{body.bytesize}\r\n\r\n" << body
    STDOUT.flush
  end
end

if ENV.has_key?("CONFORMANCE_TEST_SERVER")
  TestServer.run
  Process.exit(0)
end

def with_client(& : Client ->) : Nil
  client = Client.new(TestServer.command, Dir.current)
  yield client
ensure
  client.try(&.close)
end
