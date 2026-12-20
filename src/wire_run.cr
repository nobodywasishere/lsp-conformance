require "file_utils"
require "./client"
require "./wire_examples"
require "./search_items"

# A separate workspace keeps optional features and structural checks out
# of the semantic score. Never execute server commands or apply edits.
class WireRun
  FOLLOW = {
    "textDocument/prepareCallHierarchy" => %w[callHierarchy/incomingCalls callHierarchy/outgoingCalls],
    "textDocument/prepareTypeHierarchy" => %w[typeHierarchy/supertypes typeHierarchy/subtypes],
    "textDocument/semanticTokens/full"  => %w[textDocument/semanticTokens/full/delta],
    "textDocument/documentColor"        => %w[textDocument/colorPresentation],
    "textDocument/completion"           => %w[completionItem/resolve],
    "textDocument/documentLink"         => %w[documentLink/resolve],
    "textDocument/codeLens"             => %w[codeLens/resolve],
    "textDocument/codeAction"           => %w[codeAction/resolve],
    "textDocument/inlayHint"            => %w[inlayHint/resolve],
    "workspace/symbol"                  => %w[workspaceSymbol/resolve],
  }

  getter counts = Hash(String, Int32).new(0)
  @caps = JSON.parse("{}")
  @compatible = WireModel.new(optional_nulls: true)
  @examples : WireExamples

  def self.run(name : String, command : Array(String), verbose : Bool, logs : Bool) : Nil
    root = File.tempname("wire")
    Dir.mkdir(root)
    begin
      root = File.realpath(root)
      %w[sample.cr palette.cr].each { |file| File.copy("protocol/#{file}", File.join(root, file)) }
      log = logs ? ServerLog.new(name, STDERR) : nil
      client = Client.new(command, root, log)
      run = new(client, root, verbose ? STDOUT : nil)
      run.exercise
      puts "#{name}: #{run.counts.map { |key, count| "#{key}=#{count}" }.join(" ")}"
    ensure
      client.try(&.close)
      log.try(&.finish)
      FileUtils.rm_rf(root)
    end
  end

  def initialize(@client : Client, @root : String, @output : IO? = nil) : Nil
    @examples = WireExamples.new(Client.file_uri(File.join(@root, "sample.cr")))
  end

  def exercise : Nil
    @client.observer = ->observe(String, JSON::Any)
    @caps = @client.initialize_server(@root)
    @client.notify("initialized", {} of String => String)
    session = @examples.groups["session"]
    sync = @caps["textDocumentSync"]?
    opened = sync.try(&.as_h?).try(&.["openClose"]?) == true || !!sync.try(&.as_i?).try(&.positive?)
    if opened
      @client.notify("textDocument/didOpen", session["textDocument/didOpen"][0])
    end

    exercise_cancellation
    @examples.groups["queries"].as_h.each do |method, pair|
      result = probe(method, pair[0])
      FOLLOW[method]?.try(&.each { |child| follow(child, result) })
    end

    exercise_recovery
    save(session)
    if opened
      @client.notify("textDocument/didClose", session["textDocument/didClose"][0])
    end
  end

  # Reserved $/ notifications can be ignored, but unknown $/ requests
  # require MethodNotFound. Exercise a normal request on the same stream.
  private def exercise_recovery
    @client.notify("$/conformanceNotice", {} of String => String)
    unknown_request

    method = probe_method
    unless method
      report("recovery", "unsupported")
      return
    end

    result = @client.request(method, @examples.groups["queries"][method][0])
    report("recovery #{method}", @compatible.valid?(method, "result", result) ? "recovered" : "invalid")
  rescue ex : Client::ResponseError
    report("recovery", "rpc-error", ex.message)
  rescue Client::RequestTimeout
    report("recovery", "timeout")
  end

  private def unknown_request
    method = "$/conformanceUnknown"
    @client.request(method, JSON.parse("{}"))
    report(method, "invalid", "expected MethodNotFound")
  rescue ex : Client::ResponseError
    report("$/conformanceUnknown", ex.code == -32601 ? "method-not-found" : "invalid", ex.code)
  rescue Client::RequestTimeout
    report("$/conformanceUnknown", "timeout")
  end

  private def probe_method
    %w[textDocument/hover textDocument/documentSymbol textDocument/definition].find { |name| enabled?(name) }
  end

  # The request may have completed before the cancellation reached the
  # server. In either case it must reply to the original request ID.
  private def exercise_cancellation
    notification = "$/cancelRequest"
    method = probe_method
    unless method
      report(notification, "unsupported")
      return
    end

    params = @examples.groups["queries"][method][0]
    result = @client.request(method, params, cancel: true)
    report(notification, @compatible.valid?(method, "result", result) ? "completed" : "invalid")
  rescue ex : Client::ResponseError
    if ex.code == -32800
      report("$/cancelRequest", "cancelled")
    else
      report("$/cancelRequest", "rpc-error", ex.message)
    end
  rescue Client::RequestTimeout
    report("$/cancelRequest", "timeout")
  end

  private def save(session)
    if enabled?("textDocument/willSave")
      @client.notify("textDocument/willSave", session["textDocument/willSave"][0])
    end

    probe("textDocument/willSaveWaitUntil", session["textDocument/willSaveWaitUntil"][0])
    if enabled?("textDocument/didSave")
      params = session["textDocument/didSave"][0]
      unless @caps["textDocumentSync"]["save"].as_h?.try(&.["includeText"]?) == true
        params.as_h.delete("text")
      end
      @client.notify("textDocument/didSave", params)
    end
  end

  private def enabled?(method)
    case method
    when "typeHierarchy/subtypes", "typeHierarchy/supertypes"
      return Protocol.supported?(@caps, "prepareTypeHierarchy")
    when "textDocument/semanticTokens/full"
      return Protocol.supported?(@caps, "semanticTokens")
    when "textDocument/onTypeFormatting"
      return Protocol.supported?(@caps, "onTypeFormatting", "\n")
    end

    value = @caps
    @examples.model.methods[method]["serverCapability"].as_s.split('.').each do |key|
      value = value.as_h?.try(&.[key]?) || return false
    end
    !!value.raw
  end

  private def observe(method : String, params : JSON::Any) : Nil
    if @examples.model.methods.has_key?(method)
      report(method, @examples.model.valid?(method, "params", params) ? "received" : "invalid")
    end
  end

  private def report(method, status, detail = nil)
    counts[status] += 1
    @output.try(&.puts("  #{method}: #{status} #{detail}".rstrip))
  end

  private def probe(method, params) : JSON::Any?
    unless enabled?(method)
      report(method, "unsupported")
      return
    end

    unless @compatible.valid?(method, "params", params)
      raise "Invalid generated parameters for #{method}"
    end

    result = @client.request(method, params)
    unless @examples.model.valid?(method, "result", result)
      if @compatible.valid?(method, "result", result)
        report(method, "optional-null")
        return result
      end

      report(method, "invalid", result.to_json[0, 200])
      return
    end

    empty = result.raw.nil? || result.as_a?.try(&.empty?) || result.as_h?.try(&.["items"]?).try(&.as_a?).try(&.empty?)
    report(method, empty ? "empty" : "valid")
    result
  rescue ex : Client::ResponseError
    report(method, "rpc-error", ex.message)
    nil
  end

  private def follow(method, result)
    unless enabled?(method)
      report(method, "unsupported")
      return
    end

    if params = follow_params(method, result)
      probe(method, params)
    else
      report(method, "no-input")
    end
  end

  private def follow_params(method, result)
    if method == "completionItem/resolve" && result
      return SearchItems.completion_items(result).as_a?.try(&.first?)
    end

    template = @examples.groups["followups"][method][0]
    object = result.try(&.as_h?)
    if method.ends_with?("/delta")
      id = object.try(&.["resultId"]?) || return
      template.as_h["previousResultId"] = id
      return template
    end

    items = result.try(&.as_a?) || object.try(&.["items"]?).try(&.as_a?) || return
    choose_item(method, template, items)
  end

  private def choose_item(method, template, items)
    first = items.first? || return
    case method
    when "textDocument/colorPresentation"
      template.as_h.merge!(first.as_h)
      template
    when "codeAction/resolve"
      items.find { |item| !item["command"]?.try(&.as_s?) && !item["edit"]? }
    when "documentLink/resolve"
      items.find { |item| !item["target"]? }
    when "codeLens/resolve"
      items.find { |item| !item["command"]? }
    when "workspaceSymbol/resolve"
      items.find { |item| !item["location"]["range"]? }
    else
      method.ends_with?("/resolve") ? first : JSON::Any.new({"item" => first})
    end
  end
end
