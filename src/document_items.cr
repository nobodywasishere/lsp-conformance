require "./client"
require "./search_items"

# Resolve only relevant items. Eager links and lenses use the same
# outcome checks as their lazy counterparts.
module DocumentItems
  def self.request(client : Client, caps : JSON::Any, uri : String, check : Check, limit : Time::Span,
                   previous : Check? = nil, &) : JSON::Any
    deadline = Time.instant + limit
    items = Protocol.request(client, uri, check, limit)
    if check.feature.in?("completion", "workspaceSymbol")
      unless check.search_item?
        return items
      end

      items = SearchItems.unpack(items, check)
    end

    provider = caps["#{check.feature}Provider"]?.try(&.as_h?)
    unless items.as_a? && provider.try(&.["resolveProvider"]?) == true
      return items
    end

    method = Protocol::RESOLVERS[check.feature]
    resolved = items.as_a.map do |item|
      unless needs_resolution?(item, check) || (previous && needs_resolution?(item, previous))
        next item
      end

      remaining = deadline - Time.instant
      if remaining <= Time::Span.zero
        raise Client::RequestTimeout.new("No time left for #{method}")
      end

      reply = client.request(method, item, remaining)
      unless same_item?(check, item, reply)
        yield method, JSON::Any.new(nil)
        next JSON::Any.new(nil)
      end

      yield method, reply
      reply
    rescue Client::ResponseError
      yield method, JSON::Any.new(nil)
      JSON::Any.new(nil)
    end
    JSON::Any.new(resolved)
  rescue KeyError | TypeCastError | OverflowError
    raise Client::ResponseError.new("Malformed #{check.feature} item")
  end

  private def self.needs_resolution?(item, check)
    if check.search_item?
      return SearchItems.pending?(item, check)
    end

    if check.feature == "inlayHint"
      point = item["position"]
      return point["line"] == check.line && point["character"] == check.character &&
        !item["tooltip"]?.try(&.raw) && !!item["data"]? && EditorResults.hint_status(item, check) != "wrong"
    end

    key = check.feature == "documentLink" ? "target" : "command"
    !item[key]?.try(&.raw) && anchored?(check, item)
  end

  private def self.same_item?(check, item, reply)
    unless reply.as_h?
      return false
    end

    if check.search_item?
      return SearchItems.same_item?(check, item, reply)
    end

    if check.feature == "inlayHint"
      return item["position"] == reply["position"]? &&
        EditorResults.hint_text(item["label"]) == EditorResults.hint_text(reply["label"])
    end

    reply["range"]? == item["range"]
  end

  def self.judge(check : Check, result : JSON::Any, documents : Array(Document), current : Document? = nil) : String
    if result.as_a.empty?
      return "missing"
    end

    if check.feature == "codeLens" && current && cluttered?(result.as_a, current)
      return "wrong"
    end

    matched = result.as_a.any? do |item|
      unless item.as_h? && anchored?(check, item)
        next false
      end

      if check.feature == "codeLens"
        actionable?(item)
      else
        target = documents.find(&.labels.has_key?(check.expected))
        target && destination?(item, target.uri)
      end
    end

    matched ? "pass" : "wrong"
  end

  private def self.anchored?(check, item)
    range = item["range"]
    start = range["start"]
    finish = range["end"]
    unless start["line"] == check.line && finish["line"] == check.line
      return false
    end

    left = start["character"].as_i
    right = finish["character"].as_i
    if check.feature == "codeLens"
      return left >= 0 && left <= right
    end

    left >= 0 && check.character.in?(left...right)
  end

  # A lens on a blank line, a comment or a closing delimiter refers to
  # nothing. It means the server annotates lines without reading them.
  private def self.cluttered?(items, doc)
    lines = doc.current_text.lines
    items.any? do |item|
      line = item["range"]["start"]["line"].as_i
      (lines[line]? || "").matches?(/\A\s*(?:#.*|end|[\])}])?\s*\z/)
    end
  end

  private def self.actionable?(item)
    command = item["command"]?.try(&.as_h?) || return false
    title = command["title"]?.try(&.as_s?)
    id = command["command"]?.try(&.as_s?)
    !!(title.try(&.presence) && id.try(&.presence))
  end

  private def self.destination?(item, expected)
    value = item["target"]?.try(&.as_s?) || return false
    same_file?(value, expected)
  end

  def self.same_file?(value : String, expected : String) : Bool
    uri = URI.parse(value)
    unless uri.scheme == "file" && uri.host.to_s.in?("", "localhost") && uri.path.starts_with?('/')
      return false
    end

    File.expand_path(URI.decode(uri.path), "/") == URI.decode(URI.parse(expected).path)
  rescue URI::Error | ArgumentError
    false
  end
end
