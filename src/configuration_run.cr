require "./benchmark"
require "./fixture"

module ConfiguredHover
  private def observe(doc, check, previous = nil)
    status = nil
    deadline = Time.instant + @budget
    loop do
      result = Protocol.request(@client, doc.uri, check, deadline - Time.instant)
      status = Matcher.judge(check, result, [doc], doc)
      if status == "pass"
        return status
      end
      if previous && Matcher.judge(previous, result, [doc], doc) == "pass"
        status = "stale"
      end
      if deadline - Time.instant <= 25.milliseconds
        return status
      end
      @client.dispatch_pending(25.milliseconds)
      if deadline - Time.instant < 5.milliseconds
        return status
      end
    end
  rescue Client::RequestTimeout
    # A final retry can exhaust the budget after an earlier answer.
    status || "timeout"
  rescue Client::ResponseError
    "rpc-error"
  end
end

class ConfigurationRun
  include ConfiguredHover

  CHANGE  = Registrations::CONFIGURE
  CONTROL = "#{CHANGE} (unchanged scope)"

  def self.documents(root : String) : Array(Document)
    {"stock" => WorkspaceSettings::TARGET, "control" => "reserve.cr"}.map do |name, filename|
      path = "protocol/configuration/#{name}.cr"
      file = Fixture.new(path, File.read(path))
      check = file.checks.first
      unless file.checks.size == 1 && check.assertion == "hover.type" && check.expected == "Int32"
        raise "#{path}: expected one default integer type probe"
      end
      Document.new(path, Client.file_uri(File.join(root, filename)), file.text, file.checks)
    end
  end

  def initialize(@client : Client, @registry : Registrations, @root : String,
                 @results : Hash(String, String), @budget : Time::Span) : Nil
  end

  def exercise : Nil
    @results[CHANGE] = @results[CONTROL] = "unsupported"
    unless @registry.configuration?
      return
    end

    @results[CHANGE] = @results[CONTROL] = "unobserved"
    caps = @registry.capabilities
    unless Protocol.supported?(caps, "hover") && Protocol.supported?(caps, "publishDiagnostics")
      change
      @client.dispatch_pending(@budget)
      return
    end

    docs = ConfigurationRun.documents(@root)
    docs.each do |doc|
      item = {uri: doc.uri, languageId: "crystal", version: 1, text: doc.current_text}
      @client.notify("textDocument/didOpen", {textDocument: item})
    end
    begin
      exercise_scopes(docs)
    ensure
      docs.each { |doc| @client.notify("textDocument/didClose", {textDocument: {uri: doc.uri}}) }
    end
  end

  private def change
    @registry.settings.changed = true
    # Scoped settings cannot be represented by a single global object.
    @client.notify(CHANGE, {settings: nil})
  end

  private def exercise_scopes(docs)
    target, control = docs
    original = target.checks.first
    updated = Check.new(original.line, original.character, "hover.type", "String")
    baseline = observe(target, original)
    retained = observe(control, control.checks.first)
    @client.dispatch_pending(25.milliseconds)
    unless @registry.configuration?
      return
    end

    settings = @registry.settings
    opted_in = settings.explicit_scope? || @registry.configuration?(explicit: true)
    change
    unless opted_in && settings.scoped.includes?(false)
      @client.dispatch_pending(@budget)
      return
    end

    if baseline == "pass"
      status = observe(target, updated, original)
      if status != "pass" || settings.scoped.includes?(true)
        @results[CHANGE] = status
      end
    end
    if retained == "pass" && settings.scoped.includes?(true)
      @results[CONTROL] = observe(control, control.checks.first)
    end
  end
end
