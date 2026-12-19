require "./client"
require "./document_diagnostics"

module QuickFixes
  class NoContext < Exception
  end

  def self.request(client : Client, caps : JSON::Any, doc : Document, check : Check, limit : Time::Span,
                   pulls : DocumentDiagnostics, docs : Array(Document)) : JSON::Any
    deadline = Time.instant + limit
    diagnostics = context(client, caps, doc, check, limit, pulls, docs)
    range = {start: {line: check.line, character: 0}, end: {line: check.line, character: doc.current_text.lines[check.line].to_utf16.size}}
    params = {textDocument: {uri: doc.uri}, range: range, context: {diagnostics: diagnostics, only: ["quickfix"]}}
    result = client.request("textDocument/codeAction", params, remaining(deadline))
    actions = result.as_a?

    if diagnostics.empty? && (result.raw.nil? || actions.try(&.empty?))
      raise NoContext.new("No diagnostic or applicable action")
    end

    unless actions && caps["codeActionProvider"].as_h?.try(&.["resolveProvider"]?) == true
      return result
    end

    JSON::Any.new(actions.map { |action| resolve(client, action, deadline) })
  end

  private def self.remaining(deadline)
    limit = deadline - Time.instant
    if limit <= Time::Span.zero
      raise Client::RequestTimeout.new("No time left for quick fixes")
    end
    limit
  end

  private def self.context(client, caps, doc, check, limit, pulls, docs)
    entries = if Protocol.supported?(caps, "diagnostic")
                pulls.request(client, caps, docs, doc, check, limit)["items"].as_a
              elsif Protocol.supported?(caps, "publishDiagnostics")
                client.publication(doc.uri, doc.version, Math.min(limit, 1.second))["diagnostics"].as_a
              else
                [] of JSON::Any
              end

    entries.select do |entry|
      range = entry["range"]
      range["start"]["line"].as_i <= check.line <= range["end"]["line"].as_i
    end
  rescue Client::RequestTimeout | Client::ResponseError | KeyError | TypeCastError | OverflowError
    [] of JSON::Any
  end

  private def self.resolve(client, action, deadline)
    object = action.as_h?
    if !object || object["edit"]? || object["disabled"]? || object["command"]?.try(&.as_s?)
      return action
    end

    client.request("codeAction/resolve", action, remaining(deadline))
  rescue Client::ResponseError
    action
  end
end
