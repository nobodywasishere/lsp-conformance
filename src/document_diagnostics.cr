require "./client"

# A related report belongs to the URI in the map, independently of the
# document that triggered the pull. Cache only successfully completed pulls.
class DocumentDiagnostics
  @cache = {} of String => JSON::Any
  @sequence = 0

  def request(client : Client, caps : JSON::Any, docs : Array(Document), target : Document,
              check : Check, limit : Time::Span) : JSON::Any
    source = if check.assertion == "diagnostic.related"
               docs.find!(&.labels.has_key?(check.item_name))
             else
               target
             end
    params = parameters(caps, source.uri)
    chunks = client.diagnostic_chunks("textDocument/diagnostic", params, limit)
    reports = merge(chunks, docs, source.uri)
    reports.each do |uri, report|
      if report["resultId"]?
        @cache[uri] = report
      else
        @cache.delete(uri)
      end
    end

    reports[target.uri]? || JSON.parse(%({"kind":"unobserved"}))
  rescue KeyError | TypeCastError | OverflowError
    raise Client::ResponseError.new("Malformed document diagnostic report")
  end

  private def parameters(caps, uri)
    @sequence += 1
    params = JSON.parse({textDocument: {uri: uri}, partialResultToken: "document-diagnostics-#{@sequence}"}.to_json)
    if identifier = caps["diagnosticProvider"].as_h?.try(&.["identifier"]?)
      params.as_h["identifier"] = identifier
    end
    if cached = @cache[uri]?
      params.as_h["previousResultId"] = cached["resultId"]
    end
    params
  end

  private def merge(chunks, docs, source)
    reports = {} of String => JSON::Any
    primary = false
    chunks.each_with_index do |chunk, index|
      if chunk.raw.nil? && index == chunks.size - 1 && primary
        next
      end

      fields = chunk.as_h
      if fields["kind"]?
        reports[source] = expand(source, chunk)
        primary = true
      elsif !fields["relatedDocuments"]?
        raise Client::ResponseError.new("Invalid diagnostic progress")
      end

      fields["relatedDocuments"]?.try &.as_h.each do |uri, entry|
        doc = docs.find { |file| DocumentItems.same_file?(uri, file.uri) }
        if doc && doc.uri != source
          reports[doc.uri] = expand(doc.uri, entry)
        end
      end
    end
    unless primary
      raise Client::ResponseError.new("No primary document diagnostic report")
    end
    reports
  end

  private def expand(uri, entry)
    case entry.as_h["kind"]
    when "full"
      entry["items"].as_a.each do |item|
        item.as_h["range"].as_h["start"].as_h["line"].as_i
      end
      entry["resultId"]?.try(&.as_s)
      JSON::Any.new(entry.as_h.reject("relatedDocuments"))
    when "unchanged"
      previous = @cache[uri]? || raise Client::ResponseError.new("Unchanged report without a cached result")
      entry["resultId"].as_s
      if entry["items"]?
        raise Client::ResponseError.new("Unchanged report contains replacement items")
      end
      JSON::Any.new(previous.as_h.merge({"resultId" => entry["resultId"]}))
    else
      raise Client::ResponseError.new("Unknown document diagnostic report")
    end
  end
end
