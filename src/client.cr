require "json"
require "uri"
require "./server_log"
require "./protocol"
require "./registrations"

class Client
  REFRESH = {
    "workspace/diagnostic/refresh"     => "diagnostic",
    "workspace/semanticTokens/refresh" => "semanticTokens",
    "workspace/inlayHint/refresh"      => "inlayHint",
    "workspace/codeLens/refresh"       => "codeLens",
    "workspace/foldingRange/refresh"   => "foldingRange",
    "workspace/inlineValue/refresh"    => "inlineValue",
  }

  getter refreshes = Set(String).new
  getter content_refreshes = Set(String).new

  class ResponseError < Exception
    getter code : Int32?

    def initialize(message : String, @code : Int32? = nil) : Nil
      super(message)
    end
  end

  class RequestTimeout < Exception
  end

  # The server exited, closed its output or sent an unreadable frame. No
  # later request on this connection can succeed.
  class ConnectionLost < Exception
  end

  @id = 0
  @callback_deadline : Time::Instant?
  @messages = Channel(JSON::Any | Exception).new
  @published = {} of String => JSON::Any
  @latest = {} of String => JSON::Any

  # Whether any diagnostics were published during this session.
  getter? publishes = false
  @lost : ConnectionLost?

  @status : Process::Status?
  @exit : Channel(Process::Status)?

  getter process : Process
  property observer : Proc(String, JSON::Any, Nil)?
  property registrations : Registrations?
  property observed_progress : WorkProgress?
  getter workspace_folders = [] of NamedTuple(uri: String, name: String)
  getter folder_queries = 0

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
        general:   {positionEncodings: ["utf-16"]},
        workspace: {workspaceEdit: {documentChanges: true}, symbol: {dynamicRegistration: false, resolveSupport: {properties: ["location.range"]}},
                    diagnostics: {refreshSupport: false}},
        textDocument: {
          hover:      {contentFormat: ["markdown", "plaintext"]},
          definition: {linkSupport: true},
          references: {dynamicRegistration: false},
          completion: {completionItem: {snippetSupport: false, resolveSupport: {properties: ["documentation", "detail"]}},
                       completionList: {itemDefaults: ["data"]}},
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
          diagnostic:         {relatedDocumentSupport: true},
          publishDiagnostics: {versionSupport: true},
          callHierarchy:      {dynamicRegistration: false},
          typeHierarchy:      {dynamicRegistration: false},
          semanticTokens:     {requests: {full: {delta: true}, range: true}, tokenTypes: Protocol::TOKEN_TYPES,
                           tokenModifiers: [] of String, formats: ["relative"]},
        },
      },
    }

    if registry = registrations
      workspace_folders.replace(params[:workspaceFolders])
      expanded = JSON.parse(params.to_json)
      expanded.as_h["trace"] = JSON::Any.new("off")
      caps = expanded["capabilities"]
      caps.as_h["window"] = JSON.parse({
        workDoneProgress: true,
        showDocument:     {support: true},
        showMessage:      {messageActionItem: {additionalPropertiesSupport: true}},
      }.to_json)
      caps["workspace"].as_h["workspaceFolders"] = JSON::Any.new(true)
      caps["workspace"].as_h["applyEdit"] = JSON::Any.new(true)
      caps["workspace"].as_h["workspaceEdit"] = JSON.parse({
        documentChanges: true, failureHandling: "transactional", normalizesLineEndings: true,
        changeAnnotationSupport: {groupsOnLabel: false},
      }.to_json)
      caps["workspace"].as_h["configuration"] = JSON::Any.new(true)
      caps["workspace"].as_h["didChangeConfiguration"] = JSON.parse({dynamicRegistration: true}.to_json)
      caps["workspace"].as_h["textDocumentContent"] = JSON.parse({dynamicRegistration: true}.to_json)
      %w[diagnostics semanticTokens inlayHint codeLens foldingRange inlineValue].each do |provider|
        caps["workspace"].as_h[provider] = JSON.parse(%({"refreshSupport":true}))
      end
      caps["workspace"].as_h["fileOperations"] = JSON.parse({
        dynamicRegistration: true, willCreate: true, didCreate: true,
        willRename: true, didRename: true, willDelete: true, didDelete: true,
      }.to_json)
      caps["workspace"].as_h["didChangeWatchedFiles"] = JSON.parse({
        dynamicRegistration: true, relativePatternSupport: true,
      }.to_json)
      caps.as_h["notebookDocument"] = JSON.parse({synchronization: {dynamicRegistration: true}}.to_json)
      response = request("initialize", expanded)
      registry.capabilities = response["capabilities"]
    elsif observed_progress
      capabilities = params[:capabilities].merge(window: {workDoneProgress: true})
      response = request("initialize", params.merge(capabilities: capabilities))
    else
      response = request("initialize", params)
    end

    @server_info = response["serverInfo"]?
    response["capabilities"]
  end

  getter server_info : JSON::Any?

  def initialize(command : Array(String), root : String, log : ServerLog? = nil) : Nil
    @process = Process.new(command.first, command.skip(1), chdir: root,
      input: :pipe, output: :pipe, error: log || Process::Redirect::Close)

    @process.input.sync = true
    spawn read_messages
  end

  private def read_messages
    loop do
      message = begin
        read_frame(@process.output)
      rescue ex
        @messages.send(ex)
        return
      end

      @messages.send(message)
    end
  rescue Channel::ClosedError
    # Closing the client also wakes a sender waiting to deliver EOF.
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

  private def write(message, deadline = @callback_deadline || Time.instant + 10.seconds, method = "callback")
    body = message.to_json
    io = process.input
    remaining = deadline - Time.instant
    if remaining <= Time::Span.zero
      raise RequestTimeout.new("Timeout: #{method}")
    end

    # A pipe can make partial progress. Bound the entire frame, including
    # every retry, and never append another frame to a truncated one.
    done = Channel(Exception?).new(1)
    spawn do
      io << "Content-Length: #{body.bytesize}\r\n\r\n" << body
      done.send(nil)
    rescue ex
      done.send(ex)
    end

    select
    when error = done.receive
      if error
        raise lost(error)
      end
    when timeout(remaining)
      io.close
      raise RequestTimeout.new("Timeout: #{method}")
    end
  end

  def notify(method : String, params : (NamedTuple | Hash | JSON::Any)?, limit : Time::Span = 10.seconds) : Nil
    write({jsonrpc: "2.0", method: method, params: params}, @callback_deadline || Time.instant + limit, method)
  end

  def request(method : String, params : (NamedTuple | JSON::Any)?, limit : Time::Span = 10.seconds,
              *, cancel : Bool = false, name : String? = nil) : JSON::Any
    deadline = Time.instant + limit
    @id += 1
    id = name || @id
    write({jsonrpc: "2.0", id: id, method: method, params: params}, deadline, method)
    if cancel
      notify("$/cancelRequest", {id: id}, deadline - Time.instant)
    end

    loop do
      msg = receive_message(method, deadline)

      if dispatch(msg, deadline)
        next
      end

      if msg["id"]?.try(&.raw) == id
        if error = msg["error"]?
          raise ResponseError.new("RPC: #{error}", error.as_h?.try(&.["code"]?).try(&.as_i?))
        end

        return msg["result"]
      end
    end
  end

  # Each request is its own LSP frame. Keep one deadline for the group
  # and record replies by request ID even when the server reorders them.
  def pipeline(requests : Array(Tuple(String, JSON::Any)), limit : Time::Span = 10.seconds) : Array(Tuple(JSON::Any, Float64)?)
    start = Time.instant
    deadline = start + limit
    pending = {} of Int32 => Int32
    replies = Array(Tuple(JSON::Any, Float64)?).new(requests.size, nil)

    requests.each_with_index do |(method, params), index|
      @id += 1
      pending[@id] = index
      write({jsonrpc: "2.0", id: @id, method: method, params: params}, deadline, method)
    end

    until pending.empty?
      begin
        message = receive_message("pipeline", deadline)
        if dispatch(message, deadline)
          next
        end
      rescue RequestTimeout
        # Writing a callback response shares the group's deadline.
        # Keep completed slots even if the write retired the pipe.
        break
      end

      id = message["id"]?.try(&.as_i?)
      if id && (index = pending.delete(id))
        replies[index] = {message, (Time.instant - start).total_milliseconds}
      end
    end

    replies
  end

  def diagnostic_chunks(method : String, params : JSON::Any, limit : Time::Span) : Array(JSON::Any)
    chunks = [] of JSON::Any
    previous = observer
    token = params["partialResultToken"]
    self.observer = ->(incoming : String, payload : JSON::Any) : Nil do
      previous.try(&.call(incoming, payload))
      if incoming == "$/progress" && payload.as_h?.try(&.["token"]?) == token
        chunks << (payload["value"]? || JSON::Any.new(nil))
      end
      nil
    end

    chunks << request(method, params, limit)
  ensure
    self.observer = previous
  end

  private def editor_handler(method)
    registry = registrations || return
    case method
    when ApplyEdit::METHOD    then registry.edits
    when ShowDocument::METHOD then registry.display
    else
      if WindowMessages::METHODS.includes?(method)
        registry.messages
      end
    end
  end

  private def dispatch(msg, deadline)
    previous = @callback_deadline
    @callback_deadline = deadline
    handle_message(msg)
  ensure
    @callback_deadline = previous
  end

  private def handle_message(msg)
    incoming = msg["method"]? || return false
    params = msg["params"]? || JSON::Any.new(nil)
    observer.try(&.call(incoming.as_s, params))
    if handler = editor_handler(incoming.as_s)
      handler.receive(msg) { |reply| write(reply) }
      return true
    end

    if incoming == TraceRun::LOG
      registrations.try(&.trace.receive(params, msg.as_h.has_key?("id")))
    end

    if id = msg["id"]?
      callback(id, incoming.as_s, params)
    elsif incoming == "$/progress"
      if progress = observed_progress
        progress.receive(params, cancel: false)
      elsif token = registrations.try(&.progress.receive(params))
        notify(WorkProgress::CANCEL, {token: token})
      end
    elsif incoming == "textDocument/publishDiagnostics"
      if uri = params.as_h?.try(&.["uri"]?).try(&.as_s?)
        @publishes = true
        @published[uri] = params
        @latest[uri] = params
      end
    end

    true
  end

  private def callback(id, method, params)
    if method == WorkProgress::CREATE && (progress = observed_progress || registrations.try(&.progress))
      if progress.create(params)
        write({jsonrpc: "2.0", id: id, result: nil})
      else
        write({jsonrpc: "2.0", id: id, error: {code: -32602, message: "Invalid or reused progress token"}})
      end
      return
    end

    registry = registrations
    unless registry
      unsupported_callback(id)
      return
    end

    case method
    when WorkspaceSettings::REQUEST
      configuration_callback(id, registry.settings, params)
    when "#{Registrations::CONTENT}/refresh"
      content_callback(id, params)
    when "workspace/workspaceFolders"
      @folder_queries += 1
      write({jsonrpc: "2.0", id: id, result: workspace_folders})
    when Registrations::REGISTER, Registrations::UNREGISTER
      registration_callback(id, registry, method, params)
    else
      if REFRESH.has_key?(method)
        refreshes << method
        write({jsonrpc: "2.0", id: id, result: nil})
      else
        unsupported_callback(id)
      end
    end
  end

  private def unsupported_callback(id)
    write({jsonrpc: "2.0", id: id, error: {code: -32601, message: "Unsupported client method"}})
  end

  private def registration_callback(id, registry, method, params)
    if registry.update(method, params)
      write({jsonrpc: "2.0", id: id, result: nil})
    else
      write({jsonrpc: "2.0", id: id, error: {code: -32602, message: "Invalid or unsupported registration"}})
    end
  end

  private def configuration_callback(id, settings, params)
    if values = settings.answer(params)
      write({jsonrpc: "2.0", id: id, result: values})
    else
      write({jsonrpc: "2.0", id: id, error: {code: -32602, message: "Expected configuration items"}})
    end
  end

  private def content_callback(id, params)
    uri = params.as_h?.try(&.["uri"]?).try(&.as_s?)
    if uri && uri.matches?(/\A[a-zA-Z][a-zA-Z0-9+.-]*:\S+\z/) && !uri.matches?(/%(?![0-9a-f]{2})/i)
      content_refreshes << uri
      write({jsonrpc: "2.0", id: id, result: nil})
    else
      write({jsonrpc: "2.0", id: id, error: {code: -32602, message: "Expected a document URI"}})
    end
  end

  # Process server requests between notifications, when no client request
  # is outstanding. This also covers registrations sent after initialized.
  def dispatch_pending(limit : Time::Span) : Nil
    deadline = Time.instant + limit
    loop { dispatch(receive_message("callbacks", deadline), deadline) }
  rescue RequestTimeout
  end

  # Poll without waiting for new input. The reader hands off one frame
  # at a time, so let it offer the next buffered frame after each receive.
  def drain_pending(deadline : Time::Instant) : Nil
    loop do
      Fiber.yield
      if Time.instant >= deadline
        raise RequestTimeout.new("Timeout: draining callbacks")
      end

      select
      when msg = @messages.receive
        if msg.is_a?(Exception)
          raise lost(msg)
        end

        dispatch(msg, deadline)
      else
        return
      end
    end
  end

  def publication(uri : String, version : Int32, limit : Time::Span) : JSON::Any
    deadline = Time.instant + limit
    loop do
      if params = @published.delete(uri)
        if current?(params, version)
          return params
        end
      end

      dispatch(receive_message("textDocument/publishDiagnostics", deadline), deadline)
    end
  end

  # The last list for this text, even if it was already returned.
  def latest_publication(uri : String, version : Int32) : JSON::Any?
    params = @latest[uri]?
    if params && current?(params, version)
      params
    end
  end

  private def current?(params, version)
    reported = params["version"]?.try(&.raw)
    reported.nil? || reported == version
  end

  def discard_publication(uri : String) : Nil
    @published.delete(uri)
    @latest.delete(uri)
  end

  private def lost(cause)
    @lost ||= ConnectionLost.new("Connection lost: #{cause.message}", cause)
  end

  private def receive_message(method, deadline)
    if error = @lost
      raise error
    end

    remaining = deadline - Time.instant

    if remaining <= Time::Span.zero
      raise RequestTimeout.new("Timeout: #{method}")
    end

    select
    when msg = @messages.receive
      if msg.is_a?(Exception)
        raise lost(msg)
      end

      msg
    when timeout(remaining)
      raise RequestTimeout.new("Timeout: #{method}")
    end
  end

  # Wait for the server to exit by itself.
  def exit_status(limit : Time::Span) : Process::Status?
    if status = @status
      return status
    end

    # Wait for the process only once, even if the first call gave up.
    done = @exit ||= Channel(Process::Status).new(1).tap do |channel|
      spawn { channel.send(process.wait) }
    end

    select
    when status = done.receive
      @status = status
    when timeout(limit)
    end

    @status
  end

  def close : Nil
    unless @status || process.input.closed?
      request("shutdown", nil, 1.second)
      notify("exit", nil, 1.second)
    end
  rescue
    # The server may already have exited.
  ensure
    @messages.close

    begin
      process.input.close
    rescue IO::Error
      # The server may have closed its pipe.
    end

    unless exit_status(1.second)
      begin
        process.signal(Signal::KILL)
      rescue RuntimeError
        # It exited between the timeout and the signal.
      end

      exit_status(10.seconds)
    end
  end
end
