require "./benchmark"
require "./fixture"

# Only score an observed request after an edit. A provider may update
# without asking the client to refresh; silence is inconclusive.
class RefreshRun
  SCENARIOS = {"refresh_spec.cr" => "", "refresh_values.cr" => "values_"}
  @before : Fixture
  @after : Fixture
  @pulls = DocumentDiagnostics.new
  @uri : String

  def self.fixture(name : String) : Fixture
    path = "protocol/refresh/#{name}.cr"
    file = Fixture.new(path, File.read(path))
    Project.new("", [file]).validate
    file
  end

  def self.validate : Nil
    features = SCENARIOS.values.flat_map do |prefix|
      before = fixture("#{prefix}before")
      after = fixture("#{prefix}after")
      validate_pair(before, after)
      before.checks.map(&.feature)
    end
    unless features.sort! == Client::REFRESH.values.sort!
      raise "Expected one pair of assertions per refresh provider"
    end
  end

  private def self.validate_pair(before, after)
    unless before.checks.map(&.feature).sort! == after.checks.map(&.feature).sort!
      raise "#{after.path}: refresh providers differ from the original"
    end
    before.checks.each do |check|
      if check.feature == "foldingRange"
        old_end = before.labels[check.expected].line
        new_end = after.labels[after.checks.find!(&.feature.==("foldingRange")).expected].line
        if (new_end - old_end).abs < 2
          raise "Refresh must distinguish both closing delimiter conventions"
        end
        next
      end

      if after.checks.includes?(check)
        raise "Refresh must change the expected #{check.feature} result"
      end
    end
  end

  def initialize(@client : Client, @caps : JSON::Any, root : String,
                 @results : Hash(String, String), @budget : Time::Span, filename : String) : Nil
    prefix = SCENARIOS[filename]
    @before = RefreshRun.fixture("#{prefix}before")
    @after = RefreshRun.fixture("#{prefix}after")
    @uri = Client.file_uri(File.join(root, filename))
  end

  def exercise : Nil
    supported = providers
    if supported.empty?
      return
    end

    document = {uri: @uri, languageId: "crystal", version: 1, text: @before.text}
    @client.notify("textDocument/didOpen", {textDocument: document})
    begin
      baselines = supported.to_h { |method| {method, inspect_result(method, @before)} }
      @client.dispatch_pending(25.milliseconds)
      @client.refreshes.clear
      change
      observe(supported, baselines)
    ensure
      @client.notify("textDocument/didClose", {textDocument: {uri: @uri}})
    end
  end

  private def sync
    value = @caps["textDocumentSync"]?
    value.try(&.as_i?) || value.try(&.as_h?).try(&.["change"]?).try(&.as_i?)
  end

  private def providers
    enabled = Protocol.supported?(@caps, "publishDiagnostics") && sync.in?(1, 2)
    Client::REFRESH.keys.select do |method|
      unless @before.checks.any?(&.feature.==(Client::REFRESH[method]))
        next false
      end

      supported = enabled && Protocol.supported?(@caps, provider(method))
      @results[method] = supported ? "unobserved" : "unsupported"
      supported
    end
  end

  private def provider(method)
    feature = Client::REFRESH[method]
    if feature == "semanticTokens" && !Protocol.supported?(@caps, feature)
      return "semanticTokensRange"
    end

    feature
  end

  private def change
    edit = {text: @after.text}
    if sync == 2
      lines = @before.text.split('\n')
      finish = {line: lines.size - 1, character: lines.last.to_utf16.size}
      edit = edit.merge(range: {start: {line: 0, character: 0}, end: finish})
    end

    @client.notify("textDocument/didChange", {textDocument: {uri: @uri, version: 2}, contentChanges: [edit]})
  end

  private def observe(pending, baselines)
    deadline = Time.instant + @budget
    until pending.empty?
      method = pending.find { |key| @client.refreshes.includes?(key) }
      if method
        pending.delete(method)
        status = inspect_result(method, @after)
        @results[method] = baselines[method] == "pass" ? status : "unobserved"
      else
        remaining = deadline - Time.instant
        if remaining <= Time::Span.zero
          break
        end
        @client.dispatch_pending(Math.min(25.milliseconds, remaining))
      end
    end
  end

  private def inspect_result(method, fixture)
    feature = Client::REFRESH[method]
    check = fixture.checks.find!(&.feature.==(feature))
    original = fixture == @after ? @before.checks.find!(&.feature.==(feature)) : nil
    doc = document(fixture)
    result = case provider(method)
             when "diagnostic"
               @pulls.request(@client, @caps, [doc], doc, check, @budget)
             when "codeLens", "inlayHint"
               DocumentItems.request(@client, @caps, @uri, check, @budget, original) { |_, _| }
             when "semanticTokensRange"
               range = Check.new(check.line, check.character, "semanticTokensRange", check.expected)
               Protocol.request(@client, @uri, range, @budget)
             else
               Protocol.request(@client, @uri, check, @budget)
             end

    status = Matcher.judge(check, result, [doc], doc, @caps)
    if original
      previous = document(@before)
      if Matcher.judge(original, result, [previous], previous, @caps) == "pass"
        return "stale"
      end
    end
    status
  rescue Client::RequestTimeout
    "timeout"
  rescue Client::ResponseError
    "rpc-error"
  end

  private def document(fixture)
    Document.new(fixture.path, @uri, fixture.text, fixture.checks, fixture.labels)
  end
end
