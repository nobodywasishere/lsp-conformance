require "./latency"

class Report
  SUMMARY = [
    "Server", "Pass", "Wrong", "Missing", "Unsupported",
    "Init ms", "First query ms", "Peak RSS MiB", "End RSS MiB",
  ]

  TIMINGS = [
    "Server",
    "Warm pass", "Warm p50 ms", "Warm p95 ms", "Warm p99 ms",
    "Edit pass", "Edit p50 ms", "Edit p95 ms", "Edit p99 ms",
  ]

  @summary = [] of String
  @timings = [] of String

  def empty? : Bool
    @summary.empty?
  end

  def add(name : String, suite : Suite, init_ms : Float64, peak_rss : Int32, end_rss : Int32) : Nil
    counts = suite.counts

    @summary << row([
      name,
      counts["pass"], counts["wrong"], counts["missing"], counts["unsupported"],
      init_ms.round(1), suite.first_ms.try(&.round(2)) || "-",
      memory_mib(peak_rss), memory_mib(end_rss),
    ])

    warm = timings(suite.warm, suite.warm_pass)
    edits = timings(suite.edits, suite.edit_pass)

    @timings << row([name, *warm, *edits])
  end

  def print(output : IO = STDOUT) : Nil
    print_table(output, SUMMARY, @summary)
    print_table(output, TIMINGS, @timings)
  end

  private def memory_mib(kibibytes)
    kibibytes.zero? ? "-" : (kibibytes / 1024).round(1)
  end

  private def timings(samples, passed)
    values = Latency.percentiles(samples).map { |value| value.try(&.round(2)) || "-" }
    {"#{passed}/#{samples.size}", *values}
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
