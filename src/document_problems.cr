require "./document_diagnostics"

# The problems an editor shows for a file, whether the server publishes
# them, answers pulls or does both.
class DocumentProblems
  # Compiling after an edit can take seconds. Once a server has stayed
  # silent for several documents, stop paying the full wait for each one.
  LIMIT  = 5.seconds
  SETTLE = 500.milliseconds
  SILENT = 3

  @silent = 0

  def initialize(@client : Client, @caps : JSON::Any, @pulls : DocumentDiagnostics, @limit : Time::Span = LIMIT) : Nil
  end

  def pull? : Bool
    Protocol.supported?(@caps, "diagnostic")
  end

  def supported? : Bool
    pull? || Protocol.supported?(@caps, "publishDiagnostics")
  end

  # Merge a pull with any notification for the current text. Without pull
  # support, wait for the next notification.
  def request(docs : Array(Document), doc : Document, check : Check, limit : Time::Span) : JSON::Any
    unless pull?
      return DocumentProblems.report(@client.publication(doc.uri, doc.version, limit))
    end

    report = @pulls.request(@client, @caps, docs, doc, check, limit)
    pushed = @client.latest_publication(doc.uri, doc.version)
    unless pushed && report["items"]?
      return report
    end

    JSON.parse({kind: "full", items: report["items"].as_a + pushed["diagnostics"].as_a}.to_json)
  end

  def self.report(publication : JSON::Any) : JSON::Any
    JSON.parse({kind: "full", items: publication["diagnostics"]}.to_json)
  end

  # An empty list may precede the analysis, so a clean file must stay
  # clean. Silence only counts against a server known to publish.
  def await(doc : Document, check : Check, & : JSON::Any -> String) : String
    status = nil
    clean = check.operator.in?("empty", "noErrors")
    deadline = Time.instant + wait_limit
    pending = @client.latest_publication(doc.uri, doc.version)

    loop do
      publication = pending || @client.publication(doc.uri, doc.version, deadline - Time.instant)
      pending = nil
      status = yield DocumentProblems.report(publication)

      if status == "pass"
        unless clean
          return status
        end

        deadline = Math.min(deadline, Time.instant + SETTLE)
      end
    end
  rescue Client::RequestTimeout
    status || silence(clean)
  rescue KeyError | TypeCastError
    "wrong"
  end

  private def wait_limit
    @silent >= SILENT && !@client.publishes? ? Math.min(SETTLE, @limit) : @limit
  end

  private def silence(clean)
    @silent += 1
    clean || !@client.publishes? ? "unobserved" : "missing"
  end

  # Quick fixes need the diagnostics on one line, from either source.
  def on_line(docs : Array(Document), doc : Document, check : Check, limit : Time::Span) : Array(JSON::Any)
    deadline = Time.instant + Math.min(limit, wait_limit)
    found = pull? ? covering(request(docs, doc, check, limit), check) : [] of JSON::Any
    if found.present? || !publications_expected?
      return found
    end

    pending = @client.latest_publication(doc.uri, doc.version)
    loop do
      publication = pending || @client.publication(doc.uri, doc.version, deadline - Time.instant)
      pending = nil
      found = covering(DocumentProblems.report(publication), check)
      unless found.empty?
        return found
      end
    end
  rescue Client::RequestTimeout | Client::ResponseError | KeyError | TypeCastError | OverflowError
    [] of JSON::Any
  end

  private def publications_expected?
    Protocol.supported?(@caps, "publishDiagnostics") && (!pull? || @client.publishes?)
  end

  private def covering(report, check)
    report["items"].as_a.select do |item|
      range = item["range"]
      range["start"]["line"].as_i <= check.line <= range["end"]["line"].as_i
    end
  end
end
