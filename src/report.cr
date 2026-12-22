require "./latency"
require "./compiler_suite"
require "./score_groups"

class Report
  SUMMARY = [
    "Server", "Pass", "Wrong", "Missing", "Unsupported",
    "Init ms", "First query ms", "Peak RSS MiB", "End RSS MiB", "Pass at first",
  ]

  TIMINGS = [
    "Server",
    "Warm pass", "Warm p50 ms", "Warm p95 ms", "Warm p99 ms",
    "Edit pass", "Edit p50 ms", "Edit p95 ms", "Edit p99 ms",
  ]

  FRESHNESS = [
    "Server", "Semantic edit", "First answer", "First ms", "Correct ms", "Requests",
  ]

  RATES = [
    "Server", "Correct within budget", "Stale first answers", "Stale rate", "Skipped",
    "First p50 ms", "Correct p50 ms",
  ]

  class Totals
    getter counts = Hash(String, Int32).new(0)
    getter init_ms = [] of Float64
    getter first_ms = [] of Float64
    getter first_pass = 0
    getter peak_rss = 0
    getter end_mib = [] of Float64
    getter warm = [] of Float64
    getter edits = [] of Float64
    getter warm_total = 0
    getter edit_total = 0
    getter freshness = [] of Freshness

    getter snapshots = Hash(String, Int32).new(0)

    def add(suite : CompilerSuite) : Nil
      suite.snapshots.each { |status, count| snapshots[status] += count }
    end

    def add(suite : Suite, init_ms : Float64?, peak_rss : Int32, end_rss : Int32) : Nil
      init_ms.try { |value| @init_ms << value }
      suite.first_ms.try { |value| @first_ms << value }
      @peak_rss = Math.max(@peak_rss, peak_rss)

      if end_rss > 0
        @end_mib << end_rss / 1024
      end

      @first_pass += suite.outcomes.count(&.first.==("pass"))
      warm.concat(suite.warm)
      edits.concat(suite.edits)
      @warm_total += suite.warm_total
      @edit_total += suite.edit_total
      freshness.concat(suite.freshness)
    end
  end

  getter? verbose : Bool
  getter? check_only : Bool
  getter? tree_rss : Bool
  @groups = {} of String => Totals
  @features = {} of String => Hash(String, Hash(String, Int32))
  @scores = {} of String => ScoreGroups

  def initialize(@verbose : Bool = false, @check_only : Bool = false, @tree_rss : Bool = false) : Nil
  end

  def empty? : Bool
    @groups.empty?
  end

  def add(name : String, suite : Suite, init_ms : Float64?, peak_rss : Int32,
          end_rss : Int32, workspace : String = "") : Nil
    aggregate(name, suite, workspace).add(suite, init_ms, peak_rss, end_rss)
    scores = @scores[name] ||= ScoreGroups.new
    scores.add(suite.outcomes)
  end

  def add(name : String, suite : CompilerSuite, workspace : String = "") : Nil
    aggregate(name, suite, workspace).add(suite)
  end

  # Either transport can satisfy these checks.
  def self.method_label(feature : String) : String
    feature == "diagnostic" ? "diagnostics (push or pull)" : Protocol.method(feature)
  end

  private def aggregate(name, suite, workspace)
    by_method = @features[name] ||= {} of String => Hash(String, Int32)
    suite.features.each do |feature, counts|
      combined = by_method[Report.method_label(feature)] ||= Hash(String, Int32).new(0)
      counts.each { |status, count| combined[status] += count }
    end

    if verbose? && !workspace.empty?
      name = "#{name}/#{workspace}"
    end

    totals = @groups[name] ||= Totals.new
    suite.counts.each { |status, count| totals.counts[status] += count }
    totals
  end

  private def summary(name, totals, optional)
    counts = totals.counts

    cells = [
      name,
      counts["pass"], counts["wrong"], counts["missing"], counts["unsupported"],
      median(totals.init_ms, 1), median(totals.first_ms),
      memory_mib(totals.peak_rss), median(totals.end_mib, 1),
      totals.init_ms.empty? ? "-" : totals.first_pass,
    ]
    optional.reverse_each { |status| cells.insert(5, counts[status]) }
    row(cells)
  end

  def print(output : IO = STDOUT) : Nil
    summaries = [] of String
    latencies = [] of String
    details = [] of String
    rates = [] of String
    snapshots = [] of String

    optional = %w[partial unanswered unobserved].select do |status|
      @groups.values.any? { |totals| totals.counts[status] > 0 }
    end
    @groups.each do |name, totals|
      summaries << summary(name, totals, optional)
      unless totals.snapshots.empty?
        counts = totals.snapshots
        snapshots << row([name, counts["pass"], counts["wrong"], counts["missing"], counts["unobserved"], counts["unsupported"]])
      end

      if totals.init_ms.empty?
        next
      end

      warm = timings(totals.warm, totals.warm_total)
      edits = timings(totals.edits, totals.edit_total)
      latencies << row([name, *warm, *edits])

      unless totals.freshness.empty?
        rates << freshness_rates(name, totals.freshness)

        if verbose?
          details.concat(freshness_rows(name, totals.freshness))
        end
      end
    end

    headers = SUMMARY.dup
    optional.reverse_each { |status| headers.insert(5, status.capitalize) }
    if tree_rss?
      headers = headers.map(&.sub("RSS", "tree RSS"))
    end

    print_table(output, headers, summaries)
    print_scores(output)
    print_features(output)

    unless snapshots.empty?
      print_table(output, ["Compiler edits and undos", "Pass", "Wrong", "Missing", "Unobserved", "Unsupported scenarios"], snapshots)
    end

    unless check_only? || latencies.empty?
      print_table(output, TIMINGS, latencies)
    end

    unless details.empty?
      print_table(output, FRESHNESS, details)
    end

    unless rates.empty?
      print_table(output, RATES, rates)
    end
  end

  private def print_scores(output)
    if @scores.values.all?(&.empty?)
      return
    end

    rows = (ScoreGroups::FEATURES.keys + [ScoreGroups::EXTRAS]).map do |group|
      row([group] + @scores.values.map { |scores| "#{percent(scores.solved(group))} / #{percent(scores.accuracy(group))}" })
    end

    rows.insert(-2, row(["**Average**"] + @scores.values.map { |scores| "**#{percent(scores.average)}**" }))
    print_table(output, ["Solved / accuracy"] + @scores.keys, rows)
  end

  private def percent(share)
    share ? "#{(share * 100).round(1)}%" : "-"
  end

  private def print_features(output)
    methods = @features.values.flat_map(&.keys).uniq!.sort!
    if methods.empty?
      return
    end

    rows = methods.map do |method|
      cells = @features.values.map { |features| feature_score(features[method]?) }
      row([method] + cells)
    end

    print_table(output, ["Method (pass/tested)"] + @features.keys, rows)
  end

  private def feature_score(counts)
    unless counts
      return "-"
    end

    tested = %w[pass partial wrong missing unanswered].sum { |status| counts[status] }
    parts = [] of String
    if tested > 0
      parts << "#{counts["pass"]}/#{tested}"
    end

    %w[partial unanswered unsupported unobserved].each do |status|
      if counts[status] > 0
        parts << "#{counts[status]} #{status}"
      end
    end

    parts.join(", ")
  end

  private def freshness_rows(name, samples)
    samples.map do |sample|
      row([
        name, sample.location, sample.first_status,
        sample.first_ms.try(&.round(2)) || "-",
        sample.correct_ms.try(&.round(2)) || "-",
        sample.attempts,
      ])
    end
  end

  private def freshness_rates(name, samples)
    skipped = samples.count do |sample|
      sample.attempts.zero? && sample.first_status.in?("unsupported", "baseline failed", "unobserved")
    end
    correct = samples.count(&.correct_ms)
    replies = samples.count(&.first_ms)
    stale = samples.count(&.first_status.==("stale"))
    rate = replies.zero? ? "-" : "#{(100.0 * stale / replies).round(1)}%"

    row([
      name, "#{correct}/#{samples.size - skipped}", "#{stale}/#{replies}", rate, skipped,
      median(samples.compact_map(&.first_ms)), median(samples.compact_map(&.correct_ms)),
    ])
  end

  private def median(values, digits = 2)
    Latency.percentiles(values).first.try(&.round(digits)) || "-"
  end

  private def memory_mib(kibibytes)
    kibibytes.zero? ? "-" : (kibibytes / 1024).round(1)
  end

  private def timings(samples, attempted)
    values = Latency.percentiles(samples).map { |value| value.try(&.round(2)) || "-" }
    {"#{samples.size}/#{attempted}", *values}
  end

  private def row(cells)
    "| #{cells.join(" | ")} |"
  end

  private def print_table(output, headers, rows)
    output.puts
    output.puts row(headers)
    output.puts "|---|" + "---:|" * (headers.size - 1)
    output.puts rows.join("\n")
  end
end
