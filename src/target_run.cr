require "./configuration_run"
require "./target_fixture"

class TargetRun
  include ConfiguredHover

  SUMMARY = "textDocument/hover (cross-target)"
  ISSUES  = %w[wrong rpc-error timeout missing unobserved]

  def initialize(@client : Client, @registry : Registrations, @root : String,
                 @results : Hash(String, String), @budget : Time::Span) : Nil
  end

  def exercise : Nil
    @results[SUMMARY] = "unsupported"
    caps = @registry.capabilities
    unless Protocol.supported?(caps, "hover") && Protocol.supported?(caps, "publishDiagnostics")
      return
    end

    advertised = advertised_targets(caps) || return
    fixtures = TargetFixture.load.select { |triple, _| advertised.includes?(triple) }
    if fixtures.size < 2
      return
    end

    docs = {} of String => Document
    @registry.settings.delivered.clear
    begin
      fixtures.each do |triple, file|
        path = File.join(@root, "target-#{docs.size}.cr")
        @registry.settings.targets[path] = triple
        doc = Document.new(file.path, Client.file_uri(path), file.text, file.checks)
        item = {uri: doc.uri, languageId: "crystal", version: 1, text: doc.text}
        @client.notify("textDocument/didOpen", {textDocument: item})
        docs[triple] = doc
      end
      @client.dispatch_pending(25.milliseconds)
      compare(docs)
    ensure
      docs.each_value { |doc| @client.notify("textDocument/didClose", {textDocument: {uri: doc.uri}}) }
      @registry.settings.targets.clear
    end
  end

  private def advertised_targets(caps)
    experimental = caps["experimental"]?.try(&.as_h?) || return
    options = experimental["crystalFixture"]?.try(&.as_h?) || return
    options["targets"]?.try(&.as_a?)
  end

  private def compare(docs)
    outcomes = [] of String
    docs.each do |triple, doc|
      # Some servers ask for configuration only on the first hover.
      # Never score a response computed before that scoped pull.
      unless @registry.settings.delivered.includes?(triple)
        observe(doc, doc.checks.first)
      end
      status = "unobserved"
      if @registry.settings.delivered.includes?(triple)
        statuses = doc.checks.map { |check| observe(doc, check) }
        status = ISSUES.find { |issue| statuses.includes?(issue) } || "pass"
      end
      @results["textDocument/hover (#{triple})"] = status
      outcomes << status
    end

    @results[SUMMARY] = ISSUES.find { |issue| outcomes.includes?(issue) } || "pass"
  end
end
