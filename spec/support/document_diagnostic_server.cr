module DocumentDiagnosticServer
  @@fixed = false
  @@changed = false

  def self.receive(message : JSON::Any, &) : Nil
    mode = ENV["SEMANTIC_TEST"].lchop("pull-")
    params = message["params"]
    case message["method"]
    when "initialize"
      provider = {identifier: "parcel:💎", workspaceDiagnostics: false, interFileDependencies: mode != "local"}
      caps = {diagnosticProvider: mode == "disabled" ? nil : provider, textDocumentSync: mode == "full" ? 1 : 2}
      yield({id: message["id"], result: {capabilities: caps}})
    when "textDocument/didChange"
      @@fixed = !params["contentChanges"][0]["text"].as_s.includes?("\"12\"")
      @@changed = true
    when "textDocument/diagnostic"
      report = if params["textDocument"]["uri"] == "file:///amount.cr"
                 dependency(mode, params) { |msg| yield msg }
               else
                 main(mode, params)
               end
      yield({id: message["id"], result: report})
    when "shutdown"
      yield({id: message["id"], result: nil})
    end
  end

  private def self.dependency(mode, params, &)
    previous = params["previousResultId"]?
    report = if previous
               unchanged("amount:2")
             else
               full("amount:1", [] of JSON::Any)
             end
    if mode == "omitted" || mode == "local"
      return report
    end

    related = related_report(mode, !!previous)
    uri = mode == "foreign" ? "file:///other/main.cr" : "file://localhost/main.cr"
    map = JSON::Any.new({uri => related})
    if mode.in?("partial", "broken", "mixed", "missing-primary")
      token = params["partialResultToken"]
      yield progress("some-other-request", {relatedDocuments: {uri => false}})
      if mode.in?("mixed", "missing-primary")
        yield progress(token, {relatedDocuments: map})
        return mode == "mixed" ? report : JSON::Any.new(nil)
      end

      yield progress(token, report)
      yield progress(token, {relatedDocuments: map})
      if mode == "broken"
        yield progress(token, {relatedDocuments: false})
      end
      return JSON::Any.new(nil)
    end

    report.as_h["relatedDocuments"] = map
    report
  end

  private def self.progress(token, value)
    {method: "$/progress", params: {token: token, value: value}}
  end

  private def self.related_report(mode, previous)
    if mode == "orphan" || (previous && mode != "full")
      return unchanged("related:2")
    end

    full("related:1", [diagnostic(mode == "warning" ? 2 : 1)])
  end

  private def self.main(mode, params)
    if mode == "orphan"
      return unchanged("unavailable")
    end
    if mode == "full"
      return JSON.parse({kind: "full", items: @@fixed ? [] of JSON::Any : [diagnostic(1)]}.to_json)
    end

    if @@changed && mode == "late"
      @@changed = false
      return unchanged("lagging")
    end
    @@changed = false

    if @@fixed
      return full("clean", [diagnostic(3)])
    end
    if params["previousResultId"]?.in?("related:2", "direct:💎")
      return unchanged("direct:💎")
    end

    full("direct:💎", [diagnostic(1)])
  end

  private def self.diagnostic(severity)
    range = {start: {line: 2, character: 0}, end: {line: 2, character: 8}}
    JSON.parse({range: range, severity: severity, message: "Type de colis"}.to_json)
  end

  private def self.full(id, items)
    JSON.parse({kind: "full", resultId: id, items: items}.to_json)
  end

  private def self.unchanged(id)
    JSON.parse({kind: "unchanged", resultId: id}.to_json)
  end
end
