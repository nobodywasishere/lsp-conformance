require "digest/sha256"
require "./benchmark"

class RunExport
  @servers = {} of String => JSON::Any
  @sessions = [] of JSON::Any
  @environment : JSON::Any

  def initialize(@tree_rss : Bool = false) : Nil
    @environment = JSON.parse({
      revision:     command("git", "rev-parse", "HEAD"),
      fixtures:     command("git", "rev-parse", "HEAD:fixtures"),
      dirty:        command("git", "status", "--porcelain").try { |status| !status.empty? },
      os:           command("uname", "-sr"),
      architecture: command("uname", "-m"),
      crystal:      Crystal::VERSION,
      tree_rss:     @tree_rss,
      started_at:   Time.utc.to_rfc3339,
    }.to_json)
  end

  private def command(program, *args)
    output = IO::Memory.new
    if Process.run(program, args.to_a, output: output).success?
      output.to_s.strip
    end
  rescue File::NotFoundError
    nil
  end

  def server(name : String, command : Array(String), executable : String?) : Nil
    digest = executable.try { |path| File.open(path) { |io| Digest::SHA256.hexdigest(io) } }
    @servers[name] = JSON.parse({command: command, sha256: digest}.to_json)
  end

  def session(name : String, workspace : String, info : JSON::Any?, suite : Suite, init_ms : Float64?, peak : Int32, final : Int32) : Nil
    edits = suite.freshness.map do |sample|
      {location: sample.location, first_status: sample.first_status, first_ms: sample.first_ms,
       correct_ms: sample.correct_ms, attempts: sample.attempts}
    end

    result = JSON.parse({
      server: name, workspace: workspace, server_info: info,
      init_ms: init_ms, first_ms: suite.first_ms, failure: suite.failure,
      assertions: suite.outcomes, features: suite.features, edits: edits,
    }.to_json)

    scope = @tree_rss ? "tree" : "server"
    result.as_h["peak_#{scope}_rss_kib"] = JSON::Any.new(peak.to_i64)
    result.as_h["final_#{scope}_rss_kib"] = JSON::Any.new(final.to_i64)
    @sessions << result
  end

  def write(path : String, failed : Bool) : Nil
    # Parallel sessions finish in any order.
    @sessions.sort_by! { |session| {session["server"].as_s, session["workspace"].as_s} }
    File.tempfile(dir: File.dirname(path)) do |io|
      {schema: 1, mode: "check", environment: @environment, failed: failed,
       servers: @servers, sessions: @sessions}.to_json(io)
      io.puts
      io.close
      File.link(io.path, path)
    ensure
      io.delete
    end
  end
end
