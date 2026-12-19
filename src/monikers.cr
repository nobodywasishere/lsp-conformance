require "./client"

# Compare opaque identifiers only inside a shared scheme and scope.
# Import and export sites may have different kinds for the same symbol.
module Monikers
  SCOPES = %w[document project group scheme global]

  def self.request(client : Client, doc : Document, scope : Array(Document), check : Check, limit : Time::Span) : JSON::Any
    other = scope.find(&.labels.has_key?(check.expected)) || raise "Unknown moniker label"
    label = other.labels[check.expected]
    target = Check.new(label.line + other.offset, label.column, check.assertion, check.expected)
    deadline = Time.instant + limit
    left = Protocol.request(client, doc.uri, check, limit)
    remaining = deadline - Time.instant

    if remaining <= Time::Span.zero
      raise Client::RequestTimeout.new("No time left to compare monikers")
    end

    right = Protocol.request(client, other.uri, target, remaining)
    JSON::Any.new({"left" => left, "right" => right, "local" => JSON::Any.new(doc.uri == other.uri)})
  end

  def self.judge(check : Check, result : JSON::Any) : String
    local = result["local"].as_bool
    left = result["left"]
    right = result["right"]
    if left.raw.nil? || right.raw.nil? || left.as_a.empty? || right.as_a.empty?
      return "missing"
    end

    first = identities(left, local)
    second = identities(right, local)
    unless first && second
      return "wrong"
    end

    schemes = first.keys & second.keys
    if schemes.empty?
      return "unobserved"
    end

    same = schemes.any? { |scheme| !(first[scheme] & second[scheme]).empty? }
    same == (check.operator == "same") ? "pass" : "wrong"
  end

  private def self.identities(items, local)
    ids = Hash(String, Set(String)).new { |hash, key| hash[key] = Set(String).new }
    items.as_a.each do |item|
      scheme = item["scheme"].as_s
      id = item["identifier"].as_s
      scope = item["unique"].as_s
      if scheme.blank? || id.blank? || !SCOPES.includes?(scope)
        return
      end

      if local || scope != "document"
        ids[scheme] << id
      end
    end
    ids
  end
end
