require "./client"

# The scheme opts into a mirror of a known workspace file. Never resolve
# arbitrary callback URIs to paths or make requests for unrelated documents.
class ContentRun
  REQUEST = Registrations::CONTENT
  REFRESH = "#{REQUEST}/refresh"
  SCHEME  = "crystal-fixture"
  NAME    = "Stock 💎.cr"
  VIRTUAL = "#{SCHEME}://workspace/#{URI.encode_path(NAME)}"

  def self.sources : Tuple(String, String)
    before = File.read("protocol/content/before.cr")
    after = File.read("protocol/content/after.cr")
    if before.strip.empty? || after.strip.empty? || before.gsub("\r\n", "\n") == after.gsub("\r\n", "\n")
      raise "Expected two distinct, nonempty virtual document snapshots"
    end
    {before, after}
  end

  def self.matches?(uri : String) : Bool
    # Decode only the single path segment. Encoded separators, query
    # strings, fragments and case changes in the filename stay distinct.
    match = /\Acrystal-fixture:\/\/workspace\/([^\/?#]+)\z/i.match(uri)
    !!match && URI.decode(match[1]) == NAME
  end

  def initialize(@client : Client, @registry : Registrations, root : String,
                 @results : Hash(String, String), @budget : Time::Span) : Nil
    @path = File.join(root, NAME)
  end

  def exercise : Nil
    @results[REQUEST] = @results[REFRESH] = "unsupported"
    unless @registry.content?(SCHEME)
      return
    end

    before, after = ContentRun.sources
    publish(before, 1)
    @results[REFRESH] = "unobserved"
    @results[REQUEST] = fetch(before)
    @client.dispatch_pending(25.milliseconds)
    @client.content_refreshes.clear
    unless @results[REQUEST] == "pass" && @registry.content?(SCHEME)
      return
    end

    publish(after, 2)
    deadline = Time.instant + @budget
    until @client.content_refreshes.any? { |uri| ContentRun.matches?(uri) }
      remaining = deadline - Time.instant
      if remaining <= Time::Span.zero
        return
      end
      @client.dispatch_pending(Math.min(remaining, 25.milliseconds))
    end

    if @registry.content?(SCHEME)
      @results[REFRESH] = fetch(after, before)
    end
  end

  private def publish(text, kind)
    File.write(@path, text)
    if @registry.watched?(@path, kind)
      change = {uri: Client.file_uri(@path), type: kind}
      @client.notify(Registrations::WATCH, {changes: [change]})
    end
  end

  private def fetch(expected, previous = nil)
    reply = @client.request(REQUEST, {uri: VIRTUAL}, @budget)
    text = reply.as_h?.try(&.["text"]?).try(&.as_s?) || return "wrong"
    normalized = text.gsub("\r\n", "\n")
    if normalized == expected.gsub("\r\n", "\n")
      "pass"
    elsif previous && normalized == previous.gsub("\r\n", "\n")
      "stale"
    else
      "wrong"
    end
  rescue Client::RequestTimeout
    "timeout"
  rescue Client::ResponseError
    "rpc-error"
  end
end
