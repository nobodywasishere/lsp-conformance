require "./client"
require "./matcher"
require "./semantic_edit"
require "./freshness"
require "./outcome"
require "./quick_fixes"
require "./workspace_diagnostics"
require "./document_diagnostics"
require "./document_problems"

class MemorySampler
  getter peak = 0

  @stopped = false

  def initialize(@pid : Int64, @tree : Bool = false) : Nil
    spawn do
      until @stopped
        sample
        sleep 100.milliseconds
      end
    end
  end

  def sample : Int32
    output = IO::Memory.new
    args = @tree ? ["-axo", "pid=,ppid=,rss="] : ["-o", "rss=", "-p", @pid.to_s]
    unless Process.run("ps", args, output: output).success?
      return 0
    end

    value = @tree ? MemorySampler.tree_rss(@pid, output.to_s) : (output.to_s.strip.to_i? || 0)
    @peak = Math.max(@peak, value)
    value
  rescue
    0
  end

  # Sum a single snapshot. Adding independent process peaks would count
  # workers that never ran at the same time.
  def self.tree_rss(root : Int64, snapshot : String) : Int32
    children = Hash(Int64, Array(Int64)).new { |hash, key| hash[key] = [] of Int64 }
    memory = {} of Int64 => Int32
    snapshot.each_line do |line|
      fields = line.split
      unless fields.size == 3
        next
      end

      pid = fields[0].to_i64
      children[fields[1].to_i64] << pid
      memory[pid] = fields[2].to_i
    end

    unless memory.has_key?(root)
      return 0
    end

    pending = [root]
    total = 0
    while pid = pending.pop?
      if rss = memory.delete(pid)
        total += rss
        children[pid]?.try { |pids| pending.concat(pids) }
      end
    end

    total
  end

  def stop : Nil
    @stopped = true
  end
end

class Document
  getter uri : String
  getter checks : Array(Check)
  getter labels : Hash(String, Label)
  getter path : String
  getter text : String
  getter offset = 0
  getter edit : SemanticEdit?
  getter after_checks : Array(Check)

  getter version = 1
  @changed_text : String?

  def current_text : String
    @changed_text || (offset.zero? ? text : "\n" + text)
  end

  def initialize(@path : String, @uri : String, @text : String,
                 @checks : Array(Check), @labels : Hash(String, Label) = {} of String => Label,
                 @edit : SemanticEdit? = nil, @after_checks : Array(Check) = [] of Check) : Nil
  end

  def semantic_change(incremental : Bool, restore : Bool) : NamedTuple
    edit = @edit || raise "Missing edit in #{path}"
    change = edit.change(text, incremental, restore)
    @changed_text = restore ? nil : edit.change(text, false, false)[:text]
    @version += 1

    {textDocument: {uri: uri, version: @version}, contentChanges: [change]}
  end

  def change(incremental : Bool) : NamedTuple
    previous = @offset
    @offset = 1 - previous
    @version += 1

    prefix = @offset == 1 ? "\n" : ""
    range = {start: {line: 0, character: 0}, end: {line: previous, character: 0}}
    edit = incremental ? {range: range, text: prefix} : {text: prefix + text}

    {textDocument: {uri: uri, version: @version}, contentChanges: [edit]}
  end

  def adjusted(check : Check) : Check
    if offset.zero?
      return check
    end

    Check.new(check.line + offset, check.character, check.assertion, check.expected)
  end
end

class Suite
  ROUNDS          = 16
  FRESHNESS_LIMIT = 1.second
  RETRY_INTERVAL  = 25.milliseconds

  # Waiting out the limit for every remaining marker would take hours.
  STALL_LIMIT = 3

  # Give indexing this long to finish before settling on an answer.
  SETTLE_LIMIT    = 2.seconds
  SETTLE_INTERVAL = 100.milliseconds

  # The server asks the client to try these again: ContentModified and
  # ServerCancelled.
  RETRY_CODES = {-32801, -32802}
  RETRY_LIMIT = 3

  class Stalled < Exception
  end

  getter outcomes = [] of Outcome
  getter counts = Hash(String, Int32).new(0)
  getter features = Hash(String, Hash(String, Int32)).new { |hash, key| hash[key] = Hash(String, Int32).new(0) }
  getter warm = [] of Float64
  getter edits = [] of Float64
  getter first_ms : Float64?
  property warm_total = 0
  getter edit_total = 0
  getter freshness = [] of Freshness
  getter failure : String?
  @recorded = Set({String, Check}).new
  @timeouts = 0
  @push_baselines = {} of String => String
  @baseline = false
  @diagnostics = WorkspaceDiagnostics.new
  @pulls = DocumentDiagnostics.new
  @token_bases = {} of String => JSON::Any
  @problems : DocumentProblems

  def initialize(@client : Client, @caps : JSON::Any, @docs : Array(Document),
                 @shared_labels : Bool, @output : IO? = STDOUT, @limit : Time::Span = 10.seconds,
                 @settle : Time::Span = Time::Span.zero) : Nil
    @problems = DocumentProblems.new(@client, @caps, @pulls, Math.min(DocumentProblems::LIMIT, @limit))
  end

  def run(check_only : Bool = false) : Nil
    measure(check_only)
  rescue ex : Client::ConnectionLost | Client::RequestTimeout | Stalled
    abandon(ex.message || "Session ended early")
  end

  # Keep every answer observed so far. Score the rest as unanswered, so
  # losing a session costs its remaining markers instead of hiding them.
  def abandon(reason : String) : Nil
    @failure = reason

    @docs.each do |doc|
      doc.checks.each do |check|
        if @recorded.includes?({doc.path, check})
          next
        end

        negotiated = !@caps.as_h?.nil?
        add_outcome(doc, check, negotiated && !supported?(check) ? "unsupported" : "unanswered", " #{reason}")
      end

      doc.after_checks.each do |target|
        location = edit_location(doc, target)
        if freshness.none?(&.location.==(location))
          freshness << Freshness.new(location, "timeout")
        end
      end
    end
  end

  private def edit_location(doc, target)
    "#{doc.path}:#{target.line + 1} #{target.feature}"
  end

  private def measure(check_only)
    @baseline = true
    warm_up
    @baseline = false
    settle

    unless check_only
      measure_warm_queries
      measure_edits
    end

    measure_semantic_edits

    @docs.each do |doc|
      @client.notify("textDocument/didClose", {textDocument: {uri: doc.uri}})
    end
  end

  private def supported?(check)
    if check.assertion == "diagnostic.related"
      return related_files?
    end

    if check.feature == "diagnostic"
      return @problems.supported?
    end

    trigger = check.feature == "onTypeFormatting" ? check.trigger : nil
    Protocol.supported?(@caps, check.feature, trigger)
  end

  private def related_files?
    @caps["diagnosticProvider"]?.try(&.as_h?).try(&.["interFileDependencies"]?) == true
  end

  # These answers arrive as notifications, not as replies to a request.
  private def pushed?(check)
    check.feature == "publishDiagnostics" || (check.feature == "diagnostic" && !@problems.pull?)
  end

  private def diagnostic_report(doc, check, limit)
    case check.assertion
    when .starts_with?("workspaceDiagnostic")
      @diagnostics.request(@client, @caps, @docs, doc, limit)
    when .starts_with?("publishDiagnostics")
      DocumentProblems.report(@client.publication(doc.uri, doc.version, limit))
    when "diagnostic.related"
      @pulls.request(@client, @caps, @docs, doc, check, limit)
    else
      @problems.request(@docs, doc, check, limit)
    end
  end

  private def request(doc, check, limit = @limit)
    if EditorResults::DIAGNOSTICS.includes?(check.feature)
      return diagnostic_report(doc, check, limit)
    end

    if check.feature == "willSaveWaitUntil" && @caps["textDocumentSync"]["willSave"]? == true
      @client.notify("textDocument/willSave", Protocol.params(doc.uri, check))
    end

    if check.feature == "moniker"
      scope = @shared_labels ? @docs : [doc]
      return Monikers.request(@client, doc, scope, check, limit)
    end

    if check.feature == "colorPresentation"
      return ColorChecks.request(@client, doc, check, limit)
    end

    if Protocol::RESOLVERS.has_key?(check.feature)
      return DocumentItems.request(@client, @caps, doc.uri, check, limit) do |method, item|
        if @baseline
          status = judge(doc, check, JSON::Any.new([item]))
          features[method][status] += 1
        end
      end
    end

    if check.feature == "codeAction"
      return QuickFixes.request(@client, @caps, doc, check, limit, @problems, @docs)
    end

    Protocol.request(@client, doc.uri, check, limit)
  end

  private def request_again(doc, check)
    attempts = 0
    loop do
      return request(doc, check)
    rescue ex : Client::ResponseError
      attempts += 1
      unless ex.code.in?(RETRY_CODES) && attempts < RETRY_LIMIT
        raise ex
      end

      sleep RETRY_INTERVAL
    end
  end

  private def query(doc, check, start)
    result = request_again(doc, check)
    elapsed = (Time.instant - start).total_milliseconds
    status = judge(doc, check, result)
    @timeouts = 0
    {status, elapsed, result}
  rescue ex : Client::RequestTimeout
    {timed_out, (Time.instant - start).total_milliseconds, JSON::Any.new(ex.message)}
  rescue ex : QuickFixes::NoContext | ColorChecks::NoRange | Protocol::NoTokenId
    {"unobserved", (Time.instant - start).total_milliseconds, JSON::Any.new(ex.message)}
  rescue ex : Client::ResponseError
    # A refusal gives no answer. Only a malformed one is a wrong answer.
    {ex.code ? "unanswered" : "wrong", (Time.instant - start).total_milliseconds, JSON::Any.new(ex.message)}
  end

  private def timed_out
    @timeouts += 1
    @timeouts < STALL_LIMIT ? "unanswered" : raise Stalled.new("No reply to #{STALL_LIMIT} requests in a row")
  end

  private def judge(doc, check, result)
    Matcher.judge(check, result, @shared_labels ? @docs : [doc], doc, @caps)
  end

  private def warm_up
    start = Time.instant

    @docs.each do |doc|
      document = {uri: doc.uri, languageId: "crystal", version: 1, text: doc.text}
      @client.notify("textDocument/didOpen", {textDocument: document})

      doc.checks.each do |check|
        if check.feature == "workspaceDiagnostic"
          next
        end

        run_check(doc, check, first_ms ? Time.instant : start)
      end
    end

    # Workspace reports may depend on any open buffer in the project.
    @docs.each do |doc|
      doc.checks.select(&.feature.==("workspaceDiagnostic")).each do |check|
        run_check(doc, check, first_ms ? Time.instant : start)
      end
    end
  end

  private def run_check(doc, check, start)
    detail = ""

    if !supported?(check)
      status = "unsupported"
    elsif pushed?(check)
      status = @problems.await(doc, check) { |report| judge(doc, check, report) }
      @push_baselines["#{doc.uri} #{check.feature}"] = status
    else
      status, elapsed, result = query(doc, check, start)
      @first_ms ||= elapsed
      detail = " #{elapsed.round(2)}ms"

      if status.in?("wrong", "missing") && check.assertion == "diagnostic" && @client.publishes?
        # The server may push what its pull report omits.
        status = @problems.await(doc, check) { |report| judge(doc, check, report) }
      end

      if status.in?("wrong", "partial", "unanswered")
        detail += " #{result.to_json[0, 180]}"
      end
    end

    add_outcome(doc, check, status, detail)
  end

  private def add_outcome(doc, check, status, detail)
    @recorded << {doc.path, check}
    outcomes << Outcome.new(doc.path, check, status)
    counts[status] += 1
    features[check.feature][status] += 1
    location = "#{doc.path}:#{check.line + 1}"
    @output.try &.puts "  #{location} #{check.assertion} → #{check.expected}: #{status}#{detail}"
  end

  # An early miss may only mean that analysis was still running. Ask
  # again until the answers pass or time runs out. Then repeat every check
  # that passed, so one lucky answer among many isn't enough. An unobserved
  # answer may be a completion list that asks to be requested again.
  private def settle
    pairs = @docs.flat_map { |doc| doc.checks.map { |check| {doc, check} } }
    open = pairs.compact_map do |doc, check|
      outcome = outcomes.find! { |item| item.path == doc.path && item.check == check }
      if outcome.status.in?("pass", "partial", "wrong", "missing", "unobserved") && !pushed?(check) && check.feature != "willSaveWaitUntil"
        {doc, check, outcome}
      end
    end

    pending = open.reject { |_, _, outcome| outcome.status == "pass" }
    if pending.empty? || @settle.zero?
      return
    end

    deadline = Time.instant + @settle
    until pending.empty? || Time.instant >= deadline
      sleep SETTLE_INTERVAL
      pending.reject! { |doc, check, outcome| repeat(doc, check, outcome) == "pass" }
    end

    open.each do |doc, check, outcome|
      if outcome.status == "pass"
        repeat(doc, check, outcome)
      end
    end
  end

  private def repeat(doc, check, outcome)
    status, _, _ = query(doc, check, Time.instant)
    if status == outcome.status
      return status
    end

    [counts, features[check.feature]].each do |totals|
      totals[status] += 1
      totals[outcome.status] -= 1
      totals.reject! { |_, count| count.zero? }
    end

    outcome.status = status
    @output.try &.puts "  #{doc.path}:#{check.line + 1} #{check.assertion} → #{check.expected}: settled on #{status}"
    status
  end

  private def measure_warm_queries
    each_query do |doc, check|
      status, elapsed, _ = query(doc, check, Time.instant)
      @warm_total += 1

      # An empty or wrong answer can be fast because it skipped the work.
      if status == "pass"
        warm << elapsed
      end
    end
  end

  private def sync_kind
    # LSP allows either a sync kind or an options object with a change kind.
    sync = @caps["textDocumentSync"]?

    unless sync
      return 0
    end

    sync.as_i? || sync["change"]?.try(&.as_i?) || 0
  end

  private def measure_edits
    kind = sync_kind

    unless kind == 1 || kind == 2
      return
    end

    incremental = kind == 2

    each_query do |doc, check|
      start = Time.instant
      @client.discard_publication(doc.uri)
      @client.notify("textDocument/didChange", doc.change(incremental))
      status, elapsed, _ = query(doc, doc.adjusted(check), start)
      @edit_total += 1

      if status == "pass"
        edits << elapsed
      end
    end
  end

  private def measure_semantic_edits
    @docs.each do |doc|
      doc.after_checks.each do |target|
        scope = @shared_labels ? @docs : [doc]
        source = scope.find(&.edit) || raise "Missing edit for #{doc.path}"
        location = edit_location(doc, target)
        baseline = target.baseline(doc.checks)

        unless supports_edit?(target, doc, source)
          freshness << Freshness.new(location, "unsupported")
          next
        end

        if failure = baseline_failure(doc, baseline, target)
          freshness << Freshness.new(location, failure)
          next
        end

        forward = observe(source, doc, baseline, target, location, restore: false)

        if forward.correct_ms && ready_for_undo?(doc, target)
          observe(source, doc, target, baseline, "#{location} (undo)", restore: true)
        else
          if forward.correct_ms
            freshness << Freshness.new("#{location} (undo)", "unobserved")
          end

          undo = source.semantic_change(sync_kind == 2, restore: true)
          @client.notify("textDocument/didChange", undo)
        end
      end
    end
  end

  private def supports_edit?(target, doc, source)
    unless supported?(target) && sync_kind.in?(1, 2)
      return false
    end

    if target.feature.in?("workspaceDiagnostic", "diagnostic") && doc != source
      return pushed?(target) || related_files?
    end

    true
  end

  private def baseline_failure(doc, baseline, target)
    status = if pushed?(baseline)
               @push_baselines["#{doc.uri} #{baseline.feature}"]?
             elsif baseline.feature == "semanticTokensDelta"
               prime_tokens(doc, baseline)
             else
               classify(doc, baseline, target, @limit).first
             end
    if status == "unobserved"
      return status
    end

    @timeouts = 0
    status == "pass" ? nil : "baseline failed"
  rescue Client::RequestTimeout
    timed_out
    "baseline failed"
  rescue Client::ResponseError
    "baseline failed"
  end

  # Take the snapshot before didChange. A fresh full request afterwards
  # would only exercise a delta against the already edited document.
  private def prime_tokens(doc, check)
    @token_bases.delete(doc.uri)
    full = @client.request(Protocol.method("semanticTokens"), {textDocument: {uri: doc.uri}})
    unless full.as_h?.try(&.["resultId"]?).try(&.as_s?)
      return "unobserved"
    end

    status = judge(doc, check, full)
    if status == "pass"
      @token_bases[doc.uri] = full
    end
    status
  end

  private def ready_for_undo?(doc, target)
    target.feature != "semanticTokensDelta" || @token_bases.has_key?(doc.uri) || prime_tokens(doc, target) == "pass"
  rescue Client::RequestTimeout | Client::ResponseError
    false
  end

  private def observe(source, doc, previous, expected, location, restore)
    sample = Freshness.new(location)
    freshness << sample

    change = source.semantic_change(sync_kind == 2, restore)
    @client.discard_publication(doc.uri)
    start = Time.instant
    @client.notify("textDocument/didChange", change)

    sample.measure(start, FRESHNESS_LIMIT, RETRY_INTERVAL) do |remaining|
      classify(doc, expected, previous, remaining)
    end

    sample
  end

  private def classify(doc, expected, previous, limit)
    result = if expected.feature == "semanticTokensDelta"
               Protocol.token_delta(@client, doc.uri, @token_bases[doc.uri], limit)
             else
               request(doc, expected, limit)
             end
    received = Time.instant

    status = judge(doc, expected, result)
    old_match = judge(doc, previous, result) == "pass"

    if old_match
      status = status == "pass" ? "ambiguous" : "stale"
    end

    if expected.feature == "semanticTokensDelta"
      remember_tokens(doc, status, result)
    end

    {status, received}
  rescue Client::ResponseError | QuickFixes::NoContext | ColorChecks::NoRange
    {"error", Time.instant}
  end

  private def remember_tokens(doc, status, result)
    # A stale but valid stream may carry a new ID. Keep the stream and
    # its ID together for the next retry. Never cache malformed answers.
    if status.in?("pass", "stale") && result["resultId"]?
      @token_bases[doc.uri] = result
    elsif status == "pass"
      @token_bases.delete(doc.uri)
    end
  end

  private def each_query(&)
    queries = @docs.map do |doc|
      checks = doc.checks.select do |check|
        !pushed?(check) && !check.feature.in?("codeAction", "willSaveWaitUntil", "workspaceDiagnostic") && supported?(check)
      end
      {doc, checks}
    end

    ROUNDS.times do |round|
      queries.each do |doc, checks|
        # Odd counts already switch the starting offset each round.
        ordered = round.odd? && checks.size.even? ? checks.reverse : checks
        ordered.each { |check| yield doc, check }
      end
    end
  end
end
