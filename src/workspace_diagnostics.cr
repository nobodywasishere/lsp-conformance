require "./client"

# One instance per server session. A previous result ID identifies the
# diagnostic list for one URI, even when a dependency has since changed.
class WorkspaceDiagnostics
  @cache = {} of String => JSON::Any
  @sequence = 0

  def request(client : Client, caps : JSON::Any, docs : Array(Document), target : Document, limit : Time::Span) : JSON::Any
    @sequence += 1
    token = "workspace-diagnostics-#{@sequence}"
    previous = @cache.values.map { |entry| {uri: entry["uri"], value: entry["resultId"]} }
    params = JSON.parse({previousResultIds: previous, partialResultToken: token}.to_json)
    if identifier = caps["diagnosticProvider"]["identifier"]?
      params.as_h["identifier"] = identifier
    end

    chunks = client.diagnostic_chunks("workspace/diagnostic", params, limit)
    reports = {} of String => JSON::Any
    chunks.each do |chunk|
      chunk["items"].as_a.each do |entry|
        ingest(reports, entry, docs)
      end
    end

    # Commit only complete responses. An omitted file provides no evidence
    # of recovery; an explicit full report without an ID retires its old ID.
    reports.each do |uri, report|
      if report["resultId"]?
        @cache[uri] = report
      else
        @cache.delete(uri)
      end
    end

    reports[target.uri]? || JSON.parse(%({"kind":"unobserved"}))
  rescue KeyError | TypeCastError | OverflowError
    raise Client::ResponseError.new("Malformed workspace diagnostic report")
  end

  private def ingest(reports, entry, docs)
    uri = entry["uri"].as_s
    doc = docs.find { |file| DocumentItems.same_file?(uri, file.uri) } || return
    version = entry["version"]?
    if version && !version.raw.nil? && version.as_i != doc.version
      return
    end

    case entry["kind"]
    when "full"
      entry["resultId"]?.try(&.as_s)
      entry["items"].as_a
      reports[doc.uri] = entry
    when "unchanged"
      cached = @cache[doc.uri]? || raise Client::ResponseError.new("Unchanged report without previous diagnostics")
      entry["resultId"].as_s
      reports[doc.uri] = JSON::Any.new(entry.as_h.merge({"kind" => JSON::Any.new("full"), "items" => cached["items"]}))
    else
      raise Client::ResponseError.new("Unknown workspace diagnostic report kind")
    end
  end
end
