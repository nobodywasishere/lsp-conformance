require "./benchmark"
require "./fixture"

# The edit history and the clean control each get their own process.
class BehaviorSession
  getter documents : Hash(String, Document)
  getter sync : Int32
  getter client : Client

  @caps : JSON::Any
  @progress = WorkProgress.new(WireModel.new)

  def initialize(@client : Client, root : String, @documents : Hash(String, Document)) : Nil
    client.observed_progress = @progress
    @caps = client.initialize_server(root)
    options = @caps["textDocumentSync"]?
    @sync = options.try(&.as_i?) || options.try(&.as_h?).try(&.["change"]?).try(&.as_i?) || 0
    @open = options.try(&.as_h?).try(&.["openClose"]?) == true || !!options.try(&.as_i?).try(&.positive?)
    client.notify("initialized", {} of String => String)
    if @open
      documents.each_value do |doc|
        item = {uri: doc.uri, languageId: "crystal", version: doc.version, text: doc.text}
        client.notify("textDocument/didOpen", {textDocument: item})
      end
    end
  end

  # Indexing has no standard completion signal. Give every server the
  # same quiet period, then allow in-flight work a bounded extension.
  def settle(delay : Time::Span, budget : Time::Span = 10.seconds) : String
    client.dispatch_pending(delay)
    deadline = Time.instant + budget
    client.drain_pending(deadline)

    while @progress.pending?
      remaining = deadline - Time.instant
      if remaining <= Time::Span.zero
        return "progress-timeout"
      end

      client.dispatch_pending(Math.min(50.milliseconds, remaining))
    end

    "settled"
  rescue Client::RequestTimeout
    "progress-timeout"
  end

  def supports?(feature : String) : Bool
    @open && Protocol.supported?(@caps, feature)
  end

  def editable? : Bool
    @open && sync.in?(1, 2)
  end

  def close_documents : Nil
    if @open
      documents.each_value do |doc|
        client.notify("textDocument/didClose", {textDocument: {uri: doc.uri}})
      end
    end
  end

  def replace(doc : Document, text : String, version : Int32, previous : String) : Nil
    # Replace through EOF, including the empty last line of a terminated file.
    finish = {line: previous.count('\n'), character: previous.rpartition('\n').last.to_utf16.size}
    range = {start: {line: 0, character: 0}, end: finish}
    change = sync == 2 ? {range: range, text: text} : {text: text}
    client.notify("textDocument/didChange", {textDocument: {uri: doc.uri, version: version}, contentChanges: [change]})
  end

  def measure(probes : Hash(String, Tuple(Document, Check)), & : String, String, Float64? ->) : Nil
    enabled = probes.select { |_, (_, check)| supports?(check.feature) }
    requests = enabled.values.map do |doc, check|
      {Protocol.method(check.feature), JSON.parse(Protocol.params(doc.uri, check).to_json)}
    end

    replies = client.pipeline(requests)
    probes.each do |name, (doc, check)|
      unless enabled.has_key?(name)
        yield name, "unsupported", nil
        next
      end

      if reply = replies.shift
        message, elapsed = reply
        status = if message["error"]? || !message["result"]?
                   "rpc-error"
                 else
                   Matcher.judge(check, message["result"], [doc], doc, @caps)
                 end
        yield name, status, elapsed
      else
        yield name, "timeout", nil
      end
    end

    if client.process.input.closed?
      raise Client::RequestTimeout.new("Callback write timed out and closed the server input")
    end
  end
end
