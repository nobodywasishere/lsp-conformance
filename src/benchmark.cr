require "./client"
require "./matcher"
require "./freshness"

class MemorySampler
  getter peak = 0

  @stopped = false

  def initialize(@pid : Int64) : Nil
    spawn do
      until @stopped
        sample
        sleep 100.milliseconds
      end
    end
  end

  def sample : Int32
    output = IO::Memory.new
    Process.run("ps", ["-o", "rss=", "-p", @pid.to_s], output: output)

    value = output.to_s.strip.to_i? || 0
    @peak = Math.max(@peak, value)
    value
  rescue
    0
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

  @version = 1

  def initialize(@path : String, @uri : String, @text : String,
                 @checks : Array(Check), @labels : Hash(String, Label) = {} of String => Label) : Nil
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
  ROUNDS = 16

  getter counts = Hash(String, Int32).new(0)
  getter warm = [] of Float64
  getter edits = [] of Float64
  getter first_ms : Float64?
  getter warm_pass = 0
  getter edit_pass = 0

  def initialize(@client : Client, @caps : JSON::Any, @docs : Array(Document),
                 @shared_labels : Bool, @output : IO = STDOUT) : Nil
  end

  def run : Nil
    warm_up
    measure_warm_queries
    measure_edits

    @docs.each do |doc|
      @client.notify("textDocument/didClose", {textDocument: {uri: doc.uri}})
    end
  end

  private def supported?(check)
    @caps["#{check.feature}Provider"]?.try(&.raw)
  end

  private def request(doc, check)
    params = {
      textDocument: {uri: doc.uri},
      position:     {line: check.line, character: check.character},
    }
    method = "textDocument/#{check.feature}"

    case check.feature
    when "references"
      @client.request(method, params.merge(context: {includeDeclaration: true}))
    when "rename"
      @client.request(method, params.merge(newName: check.replacement))
    else
      @client.request(method, params)
    end
  end

  private def query(doc, check, start)
    result = request(doc, check)
    elapsed = (Time.instant - start).total_milliseconds
    status = Matcher.judge(check, result, @shared_labels ? @docs : [doc])
    {status, elapsed, result}
  rescue ex : Client::ResponseError
    {"wrong", (Time.instant - start).total_milliseconds, JSON::Any.new(ex.message)}
  end

  private def warm_up
    start = Time.instant

    @docs.each do |doc|
      document = {uri: doc.uri, languageId: "crystal", version: 1, text: doc.text}
      @client.notify("textDocument/didOpen", {textDocument: document})

      doc.checks.each do |check|
        run_check(doc, check, first_ms ? Time.instant : start)
      end
    end
  end

  private def run_check(doc, check, start)
    detail = ""

    if supported?(check)
      status, elapsed, result = query(doc, check, start)
      @first_ms ||= elapsed
      detail = " #{elapsed.round(2)}ms"

      if status == "wrong"
        detail += " #{result.to_json[0, 180]}"
      end
    else
      status = "unsupported"
    end

    counts[status] += 1
    location = "#{doc.path}:#{check.line + 1}"
    @output.puts "  #{location} #{check.assertion} → #{check.expected}: #{status}#{detail}"
  end

  private def measure_warm_queries
    each_query do |doc, check|
      status, elapsed, _ = query(doc, check, Time.instant)
      warm << elapsed

      if status == "pass"
        @warm_pass += 1
      end
    end
  end

  private def measure_edits
    # LSP allows either a sync kind or an options object with a change kind.
    sync = @caps["textDocumentSync"]?
    unless sync
      return
    end

    kind = sync.as_i? || sync["change"]?.try(&.as_i?)

    unless kind == 1 || kind == 2
      return
    end

    incremental = kind == 2

    each_query do |doc, check|
      start = Time.instant
      @client.notify("textDocument/didChange", doc.change(incremental))
      status, elapsed, _ = query(doc, doc.adjusted(check), start)
      edits << elapsed

      if status == "pass"
        @edit_pass += 1
      end
    end
  end

  private def each_query(&)
    ROUNDS.times do |round|
      @docs.each do |doc|
        # Give each check both line offsets even when the check count is even.
        checks = round.odd? && doc.checks.size.even? ? doc.checks.reverse : doc.checks

        checks.each do |check|
          if supported?(check)
            yield doc, check
          end
        end
      end
    end
  end
end
