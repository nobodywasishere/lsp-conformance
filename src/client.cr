require "json"
require "uri"
require "./server_log"
require "./protocol"
require "./registrations"

class Client
  class ResponseError < Exception
    getter code : Int32?

    def initialize(message : String, @code : Int32? = nil) : Nil
      super(message)
    end
  end

  class RequestTimeout < Exception
  end

  @id = 0
  @messages = Channel(JSON::Any | Exception).new
  @published = {} of String => JSON::Any

  getter process : Process
  property observer : Proc(String, JSON::Any, Nil)?
  property registrations : Registrations?

  def self.file_uri(path : String) : String
    URI.new(scheme: "file", host: "", path: URI.encode_path(path)).to_s
  end

  def initialize_server(root : String) : JSON::Any
    uri = Client.file_uri(root)

    params = {
      processId:        Process.pid,
      rootUri:          uri,
      rootPath:         root,
      workspaceFolders: [{uri: uri, name: "fixtures"}],
      capabilities:     {
        general:      {positionEncodings: ["utf-16"]},
        workspace:    {workspaceEdit: {documentChanges: true}, symbol: {dynamicRegistration: false, resolveSupport: {properties: ["location.range"]}}},
        textDocument: {
          hover:           {contentFormat: ["markdown", "plaintext"]},
          definition:      {linkSupport: true},
          references:      {dynamicRegistration: false},
          completion:      {completionItem: {snippetSupport: false, resolveSupport: {properties: ["documentation", "detail"]}}},
          synchronization: {willSave: true, willSaveWaitUntil: true, didSave: true},
          codeAction:      {dataSupport: true, resolveSupport: {properties: ["edit"]},
                       codeActionLiteralSupport: {codeActionKind: {valueSet: ["", "quickfix", "refactor", "source"]}}},
          documentLink:       {tooltipSupport: true},
          formatting:         {dynamicRegistration: false},
          rangeFormatting:    {dynamicRegistration: false, rangesSupport: true},
          onTypeFormatting:   {dynamicRegistration: false},
          codeLens:           {dynamicRegistration: false},
          colorProvider:      {dynamicRegistration: false},
          linkedEditingRange: {dynamicRegistration: false},
          moniker:            {dynamicRegistration: false},
          inlineValue:        {dynamicRegistration: false},
          inlineCompletion:   {dynamicRegistration: false},
          rename:             {prepareSupport: true, prepareSupportDefaultBehavior: 1},
          declaration:        {linkSupport: true},
          typeDefinition:     {linkSupport: true},
          implementation:     {linkSupport: true},
          documentSymbol:     {hierarchicalDocumentSymbolSupport: true},
          documentHighlight:  {dynamicRegistration: false},
          selectionRange:     {dynamicRegistration: false},
          foldingRange:       {lineFoldingOnly: true},
          signatureHelp:      {signatureInformation: {activeParameterSupport: true}},
          inlayHint:          {dynamicRegistration: false, resolveSupport: {properties: ["tooltip"]}},
          diagnostic:         {relatedDocumentSupport: false},
          publishDiagnostics: {versionSupport: true},
          callHierarchy:      {dynamicRegistration: false},
          typeHierarchy:      {dynamicRegistration: false},
          semanticTokens:     {requests: {full: {delta: true}, range: true}, tokenTypes: Protocol::TOKEN_TYPES,
                           tokenModifiers: [] of String, formats: ["relative"]},
        },
      },
    }

    if registry = registrations
      expanded = JSON.parse(params.to_json)
      caps = expanded["capabilities"]
      caps["workspace"].as_h["fileOperations"] = JSON.parse({
        dynamicRegistration: true, willCreate: true, didCreate: true,
        willRename: true, didRename: true, willDelete: true, didDelete: true,
      }.to_json)
      caps.as_h["notebookDocument"] = JSON.parse({synchronization: {dynamicRegistration: true}}.to_json)
      response = request("initialize", expanded)
      registry.capabilities = response["capabilities"]
    else
      response = request("initialize", params)
    end

    response["capabilities"]
  end

  def initialize(command : Array(String), root : String, log : ServerLog? = nil) : Nil
    @process = Process.new(command.first, command.skip(1), chdir: root,
      input: :pipe, output: :pipe, error: log || Process::Redirect::Close)

    spawn do
      loop { @messages.send(read_frame(@process.output)) }
    rescue ex
      unless @messages.closed?
        @messages.send(ex)
      end
    end
  end

  private def read_frame(io)
    length = nil

    while !(header = io.read_line.strip).empty?
      key, _, value = header.partition(':')

      if key.downcase == "content-length"
        length = value.strip.to_i
      end
    end

    JSON.parse(io.read_string(length || raise "Missing Content-Length"))
  end

  private def write(message)
    body = message.to_json
    io = process.input

    io << "Content-Length: #{body.bytesize}\r\n\r\n" << body
    io.flush
  end

  def notify(method : String, params : (NamedTuple | Hash | JSON::Any)?) : Nil
    write({jsonrpc: "2.0", method: method, params: params})
  end

  def request(method : String, params : (NamedTuple | JSON::Any)?, limit : Time::Span = 10.seconds,
              *, cancel : Bool = false) : JSON::Any
    @id += 1
    write({jsonrpc: "2.0", id: @id, method: method, params: params})
    if cancel
      notify("$/cancelRequest", {id: @id})
    end

    deadline = Time.instant + limit

    loop do
      msg = receive_message(method, deadline)

      if dispatch(msg)
        next
      end

      if msg["id"]?.try(&.as_i?) == @id
        if error = msg["error"]?
          raise ResponseError.new("RPC: #{error}", error.as_h?.try(&.["code"]?).try(&.as_i?))
        end

        return msg["result"]
      end
    end
  end

  private def dispatch(msg)
    incoming = msg["method"]? || return false
    params = msg["params"]? || JSON::Any.new(nil)
    observer.try(&.call(incoming.as_s, params))

    if id = msg["id"]?
      callback(id, incoming.as_s, params)
    elsif incoming == "textDocument/publishDiagnostics"
      if uri = params.as_h?.try(&.["uri"]?).try(&.as_s?)
        @published[uri] = params
      end
    end

    true
  end

  private def callback(id, method, params)
    registry = registrations
    unless registry && method.in?(Registrations::REGISTER, Registrations::UNREGISTER)
      write({jsonrpc: "2.0", id: id, error: {code: -32601, message: "Unsupported client method"}})
      return
    end

    if registry.update(method, params)
      write({jsonrpc: "2.0", id: id, result: nil})
    else
      write({jsonrpc: "2.0", id: id, error: {code: -32602, message: "Invalid or unsupported registration"}})
    end
  end

  # Process server requests between notifications, when no client request
  # is outstanding. This also covers registrations sent after initialized.
  def dispatch_pending(limit : Time::Span) : Nil
    deadline = Time.instant + limit
    loop { dispatch(receive_message("callbacks", deadline)) }
  rescue RequestTimeout
  end

  def publication(uri : String, version : Int32, limit : Time::Span) : JSON::Any
    deadline = Time.instant + limit
    loop do
      if params = @published.delete(uri)
        unless params["version"]? && params["version"] != version
          return params
        end
      end

      dispatch(receive_message("textDocument/publishDiagnostics", deadline))
    end
  end

  def discard_publication(uri : String) : Nil
    @published.delete(uri)
  end

  private def receive_message(method, deadline)
    remaining = deadline - Time.instant

    if remaining <= Time::Span.zero
      raise RequestTimeout.new("Timeout: #{method}")
    end

    select
    when msg = @messages.receive
      if msg.is_a?(Exception)
        raise msg
      end

      msg
    when timeout(remaining)
      raise RequestTimeout.new("Timeout: #{method}")
    end
  end

  def close : Nil
    request("shutdown", nil, 1.second)
    notify("exit", nil)
  rescue
    # The server may already have exited.
  ensure
    @messages.close

    begin
      process.input.close
    rescue IO::Error
      # The server may have closed its pipe.
    end

    done = Channel(Nil).new(1)

    spawn do
      process.wait
      done.send(nil)
    end

    select
    when done.receive
    when timeout(1.second)
      begin
        process.signal(Signal::KILL)
      rescue RuntimeError
        # It exited between the timeout and the signal.
      end

      done.receive
    end
  end
end
