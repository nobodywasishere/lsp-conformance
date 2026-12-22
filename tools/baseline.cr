require "../src/fixture"

# Keep each observation in run order, including missing undos. Only fold
# repeated values when all runs agree.
class Baseline
  private alias Key = Tuple(String, Int32, Int32, String, String)

  @servers : Array(String)
  @environment : JSON::Any

  def initialize(@runs : Array(JSON::Any), @projects : Array(Project), @commands : Hash(String, Array(String))) : Nil
    unless @runs.size >= 3
      raise "Supply at least three runs"
    end

    @servers = @commands.keys
    if @servers.empty? || @projects.empty?
      raise "Expected servers and projects"
    end

    @environment = environment(@runs.first)
    starts = @runs.map(&.["environment"]["started_at"].as_s)
    unless starts.uniq.size == starts.size
      raise "Duplicate run start"
    end

    @runs.each do |run|
      validate(run)
    end
  end

  private def environment(run)
    JSON::Any.new(run["environment"].as_h.reject("started_at"))
  end

  private def validate(run)
    unless run["schema"] == 1 && run["mode"] == "check" && run["failed"] == false
      raise "Expected successful --check export"
    end

    unless environment(run) == @environment && @environment["dirty"] == false &&
           @environment["revision"].as_s? && @environment["fixtures"].as_s?
      raise "Expected matching clean revisions and environments"
    end

    validate_servers(run["servers"])

    expected = @servers.cartesian_product(@projects.map(&.name))
    observed = run["sessions"].as_a.map { |session| {session["server"].as_s, session["workspace"].as_s} }
    unless observed.sort == expected.sort
      raise "Missing or duplicate workspace"
    end
  end

  private def validate_servers(servers)
    unless servers == @runs.first["servers"] && servers.as_h.keys.sort! == @servers.sort
      raise "Server set or binary changed"
    end

    @commands.each do |name, command|
      unless servers[name]["command"] == command && servers[name]["sha256"].as_s?.try(&.matches?(/\A[0-9a-f]{64}\z/))
        raise "Missing or mismatched executable for #{name}"
      end
    end
  end

  def render : String
    lines = [] of String
    info = @servers.to_h do |name|
      values = @runs.flat_map(&.["sessions"].as_a).select { |session| session["server"] == name }.map(&.["server_info"]).uniq!
      unless values.size == 1
        raise "Server identity changed for #{name}"
      end

      {name, values.first}
    end

    lines << {schema: 1, environment: @environment, started_at: @runs.map(&.["environment"]["started_at"]),
              servers: @runs.first["servers"], server_info: info}.to_json

    @projects.each do |project|
      rows = @servers.to_h do |name|
        sessions = @runs.map do |run|
          run["sessions"].as_a.find! { |session| session["server"] == name && session["workspace"] == project.name }
        end

        {name, sessions.map { |session| outcomes(session, project) }}
      end

      rows.values.first.first.each_key do |key|
        results = rows.transform_values do |samples|
          values = samples.map(&.[key])
          values.uniq.size == 1 ? values.first : values
        end

        lines << {check: key, results: results}.to_json
      end
    end

    lines.join('\n') + "\n"
  end

  private def outcomes(session, project)
    results = {} of (Key | String) => String?
    assertions = session["assertions"].as_a
    edits = session["edits"].as_a
    markers = assertions.to_h do |item|
      key = {item["path"].as_s, item["line"].as_i, item["character"].as_i, item["assertion"].as_s, item["expected"].as_s}
      status = item["status"].as_s
      unless status.in?("pass", "partial", "wrong", "missing", "unanswered", "unsupported", "unobserved")
        raise "Unknown assertion status #{status}"
      end

      {key, status}
    end
    observations = edits.to_h { |edit| {edit["location"].as_s, edit} }
    unless markers.size == assertions.size && observations.size == edits.size
      raise "Duplicate result"
    end

    project.files.each do |file|
      file.checks.each do |check|
        key = {file.path, check.line, check.character, check.assertion, check.expected}
        results[key] = markers.delete(key) || raise "Missing marker #{key}"
      end

      file.after_checks.each do |check|
        location = "#{file.path}:#{check.line + 1} #{check.feature}"
        forward = observations.delete(location) || raise "Missing edit #{location}"
        results[location] = edit_status(forward)
        undo = "#{location} (undo)"
        results[undo] = nil
        if forward["correct_ms"].as_f?
          restored = observations.delete(undo) || raise "Missing undo #{location}"
          results[undo] = edit_status(restored)
        end
      end
    end

    unless markers.empty? && observations.empty?
      raise "Unexpected results"
    end

    results
  end

  private def edit_status(edit)
    status = edit["first_status"].as_s
    if edit["attempts"] == 0
      return "skipped: #{status}"
    end

    if status != "pass" && edit["correct_ms"].as_f?
      return "#{status} then pass"
    end

    status
  end
end
