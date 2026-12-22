require "file_utils"
require "./client"

# Rules that LSP and JSON-RPC state outright. Unlike the feature scores,
# no expectation here depends on Crystal or on taste.
class ComplianceRun
  # Lines and columns after EDITS: the name is defined on line 1 and used
  # behind a character that takes two UTF-16 units.
  SOURCE = "def first_total\n  1\nend\n\nlabel = \"💎\"; first_total\n"
  LINE   = "# 💎\n"
  TWICE  = "first_total + first_total"
  USE    = {line: 5, character: 28}

  CHECKS = [
    "request before initialize", "second initialize", "position encoding",
    "string request ID", "unknown request", "unknown notification", "missing parameters",
    "ordered UTF-16 changes", "undeclared location links", "undeclared nested symbols", "undeclared label offsets",
    "shutdown reply", "request after shutdown", "exit after shutdown", "exit without shutdown",
  ]

  getter results = {} of String => String
  @root : String

  def self.run(name : String, command : Array(String), logs : Bool = false, output : IO = STDOUT) : Nil
    root = File.tempname("compliance")
    Dir.mkdir(root)
    begin
      root = File.realpath(root)
      log = logs ? ServerLog.new(name, STDERR) : nil
      run = new(command, root, log)
      run.exercise
      run.results.each { |check, status| output.puts "#{name} #{check}: #{status}" }
      tested = run.results.values.reject(&.in?("unsupported", "unobserved"))
      output.puts "#{name} compliance: #{tested.count("pass")}/#{tested.size}"
    ensure
      log.try(&.finish)
      FileUtils.rm_rf(root)
    end
  end

  def initialize(@command : Array(String), @root : String, @log : ServerLog? = nil,
                 @limit : Time::Span = 5.seconds) : Nil
    @uri = Client.file_uri(File.join(@root, "main.cr"))
    @caps = JSON::Any.new(nil)
  end

  def exercise : Nil
    File.write(File.join(@root, "main.cr"), SOURCE)
    session { |client| startup(client) }
    session do |client|
      open(client)
      messages(client)
      changes(client)
      plain_answers(client)
      shutdown(client)
    end

    session do |client|
      open(client)
      check("exit without shutdown") { exits?(client, 1) }
    end

    # A session that never started leaves its checks unanswered.
    CHECKS.each { |name| results[name] ||= "unanswered" }
  end

  private def session(&)
    client = Client.new(@command, @root, @log)
    yield client
  rescue Client::ResponseError | Client::RequestTimeout | Client::ConnectionLost
    # The checks that need this session count as unanswered.
  ensure
    client.try(&.close)
  end

  private def check(name, &)
    passed = yield
    results[name] = passed ? "pass" : "wrong"
  rescue Client::RequestTimeout
    results[name] = "unanswered"
  rescue Client::ConnectionLost
    results[name] = "disconnected"
  rescue Client::ResponseError | TypeCastError | KeyError
    results[name] = "wrong"
  end

  # Whether the server refuses with this code, or with any code.
  private def refuses?(client, method, params, code = nil)
    client.request(method, params, @limit)
    false
  rescue ex : Client::ResponseError
    code.nil? || ex.code == code
  end

  private def begin_session(client)
    params = {processId: Process.pid, rootUri: Client.file_uri(@root), capabilities: {} of String => String}
    client.request("initialize", params, @limit)
  end

  private def at(position)
    {textDocument: {uri: @uri}, position: position}
  end

  private def startup(client)
    check("request before initialize") do
      refuses?(client, "textDocument/hover", at({line: 0, character: 4}), -32002)
    end

    encoding = begin_session(client)["capabilities"]["positionEncoding"]?
    check("position encoding") { encoding.nil? || encoding == "utf-16" }
    client.notify("initialized", {} of String => String)
    check("second initialize") do
      begin_session(client)
      false
    rescue Client::ResponseError
      true
    end
  end

  private def open(client)
    @caps = begin_session(client)["capabilities"]
    client.notify("initialized", {} of String => String)
    document = {uri: @uri, languageId: "crystal", version: 1, text: SOURCE}
    client.notify("textDocument/didOpen", {textDocument: document})
  end

  private def messages(client)
    check("unknown request") { refuses?(client, "textDocument/conformanceUnknown", at(USE), -32601) }

    # Only a reply under the same ID ends either request.
    check("string request ID") do
      client.request("textDocument/conformanceUnknown", at(USE), @limit, name: "conformance")
      true
    rescue Client::ResponseError
      true
    end

    unless supported?("hover")
      ["unknown notification", "missing parameters"].each { |name| results[name] = "unsupported" }
      return
    end

    check("missing parameters") { refuses?(client, "textDocument/hover", JSON.parse("{}")) }
    check("unknown notification") do
      client.notify("$/conformanceUnknown", {} of String => String)
      client.request("textDocument/hover", at({line: 0, character: 4}), @limit)
      true
    end
  end

  # Each change applies to the text left by the one before it.
  private def changes(client)
    unless supported?("definition") && sync_kind.in?(1, 2)
      results["ordered UTF-16 changes"] = "unsupported"
      return
    end

    client.notify("textDocument/didChange", {textDocument: {uri: @uri, version: 2}, contentChanges: content_changes})
    check("ordered UTF-16 changes") do
      starts = locations(client).map { |item| (item["range"]? || item["targetSelectionRange"])["start"] }
      starts.size == 1 && starts.first["line"] == 1
    end
  end

  private def content_changes
    inserted = LINE + SOURCE
    if sync_kind == 1
      final = inserted.sub("; first_total", "; #{TWICE}")
      return [{text: inserted}, {text: final}]
    end

    origin = {line: 0, character: 0}
    name = {start: {line: 5, character: 14}, end: {line: 5, character: 25}}
    [{range: {start: origin, end: origin}, text: LINE}, {range: name, text: TWICE}]
  end

  # This client declares no optional response forms.
  private def plain_answers(client)
    optional("undeclared location links", "definition") do
      items = locations(client)
      items.empty? ? nil : items.all?(&.["uri"]?)
    end

    optional("undeclared nested symbols", "documentSymbol") do
      items = client.request("textDocument/documentSymbol", {textDocument: {uri: @uri}}, @limit).as_a? || [] of JSON::Any
      items.empty? ? nil : items.all?(&.["location"]?)
    end

    optional("undeclared label offsets", "signatureHelp") do
      text = "def scale(value : Int32)\n  value\nend\n\nscale(1)\n"
      uri = Client.file_uri(File.join(@root, "scale.cr"))
      client.notify("textDocument/didOpen", {textDocument: {uri: uri, languageId: "crystal", version: 1, text: text}})
      help = client.request("textDocument/signatureHelp", {textDocument: {uri: uri}, position: {line: 4, character: 6}}, @limit)
      signatures = help.as_h?.try(&.["signatures"].as_a) || [] of JSON::Any
      labels = signatures.flat_map { |signature| signature["parameters"]?.try(&.as_a?) || [] of JSON::Any }.map(&.["label"])
      labels.empty? ? nil : labels.all?(&.as_s?)
    end
  end

  # An empty answer shows nothing about its form.
  private def optional(name, feature, &)
    unless supported?(feature)
      results[name] = "unsupported"
      return
    end

    formed = nil
    check(name) do
      formed = yield
      formed != false
    end

    if formed.nil? && results[name] == "pass"
      results[name] = "unobserved"
    end
  end

  private def shutdown(client)
    check("shutdown reply") { client.request("shutdown", nil, @limit).raw.nil? }
    check("request after shutdown") do
      refuses?(client, "textDocument/hover", at({line: 1, character: 4}), -32600)
    end
    check("exit after shutdown") { exits?(client, 0) }
  end

  private def exits?(client, code)
    client.notify("exit", nil, @limit)
    status = client.exit_status(@limit) || raise Client::RequestTimeout.new("Timeout: exit")
    status.normal_exit? && status.exit_code == code
  end

  private def locations(client)
    result = client.request("textDocument/definition", at(USE), @limit)
    result.as_a? || (result.as_h? ? [result] : [] of JSON::Any)
  end

  private def supported?(feature)
    provider = @caps["#{feature}Provider"]?
    !provider.nil? && !provider.raw.in?(nil, false)
  end

  private def sync_kind
    sync = @caps["textDocumentSync"]? || return 0
    sync.as_i? || sync["change"]?.try(&.as_i?) || 0
  end
end
