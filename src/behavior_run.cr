require "file_utils"
require "./behavior_session"

class BehaviorRun
  FOCUS = "protocol/behavior.cr"
  FORMS = "fixtures/language/methods/nilable_shorthand.cr"

  getter results = {} of String => String
  getter timings = {} of String => Float64
  @edit_files : Array(Fixture)

  def self.fixtures : Array(Fixture)
    paths = Dir.glob("fixtures/language/edits/*.cr").sort
    if paths.empty?
      raise "Missing behavior edits"
    end

    files = ([FOCUS, FORMS] + paths).map { |path| Fixture.new(path, File.read(path)) }
    Project.new("", files).validate
    focus = files.first
    rename = focus.checks.find! { |check| check.feature == "rename" }
    if rename.replacement.to_utf16.size <= focus.labels["use"].width
      raise "Behavior rename must extend beyond the original identifier"
    end

    types = files[1].checks.select(&.assertion.==("hover.type"))
    unless types.size == 3 && types.map(&.expected).uniq!.size == 1
      raise "Expected three equivalent receiver expressions"
    end

    files.skip(2).each do |file|
      unless file.after_checks.first?.try(&.assertion) == "hover.type"
        raise "Expected a hover edit in #{file.path}"
      end
    end
    files
  end

  def initialize(@command : Array(String), @delay : Time::Span = 3.seconds, @log : ServerLog? = nil) : Nil
    @files = BehaviorRun.fixtures
    @edit_files = @files.select(&.edit)
  end

  def exercise : Nil
    session(fresh: false) do |live|
      initial = opening(live)
      measure_group(live, "opening", initial)
      results["wait/replay"] = live.settle(@delay)
      measure_group(live, "replay", initial)
      navigation(live)
      equivalent_forms(live)
      if live.editable?
        edit_round(live, false)
        edit_round(live, true)
        rename_and_shift(live)
      else
        results["changes"] = "unsupported"
      end
    end

    if results["changes"]? == "unsupported"
      return
    end

    session(fresh: true) do |fresh|
      results["wait/fresh"] = fresh.settle(@delay)
      measure_group(fresh, "fresh", edits(fresh, true))
    end
    compare_history
  end

  private def session(fresh, &)
    root = File.tempname("behavior")
    Dir.mkdir(root)
    begin
      root = File.realpath(root)
      docs = @files.to_h do |file|
        path = File.join(root, File.basename(file.path))
        text = file.text
        if fresh && (edit = file.edit)
          text = edit.change(text, false, false)[:text]
        end

        File.write(path, text)
        doc = Document.new(file.path, Client.file_uri(path), text, file.checks, file.labels, file.edit, file.after_checks)
        {file.path, doc}
      end

      client = Client.new(@command, root, @log)
      session = BehaviorSession.new(client, root, docs)
      yield session
      session.close_documents
    ensure
      client.try(&.close)
      FileUtils.rm_rf(root)
    end
  end

  private def edit_name(file)
    File.basename(file.path, ".cr")
  end

  private def edits(session, changed)
    @edit_files.to_h do |file|
      target = file.after_checks.first
      check = changed ? target : target.baseline(file.checks)
      {edit_name(file), {session.documents[file.path], check}}
    end
  end

  private def opening(session)
    probes = edits(session, false)
    doc = session.documents[FOCUS]
    doc.checks.each do |check|
      unless check.feature == "rename"
        probes[check.feature] = {doc, check}
      end
    end

    probes
  end

  private def measure_group(session, phase, probes)
    session.measure(probes) do |name, status, elapsed|
      key = "#{phase}/#{name}"
      results[key] = status
      if elapsed
        timings[key] = elapsed
      end
    end
  end

  private def edit_round(session, restore)
    @edit_files.each do |file|
      doc = session.documents[file.path]
      session.client.notify("textDocument/didChange", doc.semantic_change(session.sync == 2, restore))
    end

    phase = restore ? "undo" : "edited"
    results["wait/#{phase}"] = session.settle(@delay)
    measure_group(session, phase, edits(session, !restore))
  end

  private def compare_history
    settled = %w[replay edited fresh].all? { |phase| results["wait/#{phase}"] == "settled" }
    @edit_files.each do |file|
      key = edit_name(file)
      edited = results["edited/#{key}"]
      fresh = results["fresh/#{key}"]
      results["history/#{key}"] = if !settled || results["replay/#{key}"] != "pass" || !edited.in?("pass", "wrong", "missing") || !fresh.in?("pass", "wrong", "missing")
                                    "unobserved"
                                  elsif edited == "pass" && fresh == "pass"
                                    "pass"
                                  elsif fresh == "pass"
                                    "edited-only-miss"
                                  elsif edited == "pass"
                                    "fresh-only-miss"
                                  else
                                    "both-missed"
                                  end
    end
  end

  private def navigation(session)
    doc = session.documents[FOCUS]
    use = doc.labels["use"]
    origin = doc.labels["declaration"]
    probes = [0, use.width // 2, use.width - 1].to_h do |delta|
      {"cursor-#{delta}", {doc, Check.new(use.line, use.column + delta, "definition", "declaration")}}
    end
    probes["exclude-shadow"] = {doc, Check.new(use.line, use.column, "references.excludes", "unrelated")}
    measure_group(session, "navigation", probes)

    summarize("navigation", probes.keys.select(&.starts_with?("cursor-")))

    # Only follow an observed definition once it matches the known binding.
    if results["navigation/cursor-0"] == "pass"
      back = Check.new(origin.line, origin.column, "references", "declaration, use")
      measure_group(session, "navigation", {"round-trip" => {doc, back}})
    else
      results["navigation/round-trip"] = "unobserved"
    end
  end

  private def equivalent_forms(session)
    doc = session.documents[FORMS]
    probes = doc.checks.select(&.feature.==("hover")).to_h do |check|
      {"line-#{check.line + 1}", {doc, check}}
    end
    measure_group(session, "equivalent", probes)
    summarize("equivalent", probes.keys)
  end

  # Agreement alone cannot turn identical misses into a success.
  private def summarize(phase, keys)
    states = keys.map { |key| results["#{phase}/#{key}"] }
    results["#{phase}/consistency"] = if states.any? { |state| !state.in?("pass", "wrong", "missing") }
                                        "unobserved"
                                      elsif states.all?(&.==("pass"))
                                        "pass"
                                      elsif states.includes?("pass")
                                        "inconsistent"
                                      else
                                        "all-missed"
                                      end
  end

  private def rename_and_shift(session)
    doc = session.documents[FOCUS]
    version = 1
    text = doc.text
    width = doc.labels["use"].width
    if renamed = rename(session, doc)
      version += 1
      session.replace(doc, renamed, version, text)
      text = renamed
      width = doc.checks.find! { |check| check.feature == "rename" }.replacement.to_utf16.size
      recheck(session, doc, "renamed", 0, text, width)
    end

    shifted = "# 💎\n" + text
    session.replace(doc, shifted, version + 1, text)
    recheck(session, doc, "comment", 1, shifted, width)
  end

  private def rename(session, doc)
    unless session.supports?("rename")
      results["rename"] = "unsupported"
      return
    end

    check = doc.checks.find! { |item| item.feature == "rename" }
    response = Protocol.request(session.client, doc.uri, check, 10.seconds)
    status = Matcher.judge(check, response, [doc], doc)
    results["rename"] = status
    if status == "pass"
      TextEdits.renamed_text(response, doc)
    end
  rescue Client::ResponseError
    results["rename"] = "rpc-error"
    nil
  rescue Client::RequestTimeout
    results["rename"] = "timeout"
    nil
  end

  private def recheck(session, doc, phase, offset, text, width)
    labels = doc.labels.to_h do |key, item|
      {key, Label.new(item.line + offset, item.column, key == "unrelated" ? item.width : width)}
    end
    use = labels["use"]
    cursor = use.column + width - 1
    shifted = Document.new(doc.path, doc.uri, text, doc.checks, labels)
    probes = {
      "definition" => {shifted, Check.new(use.line, cursor, "definition", "declaration")},
      "references" => {shifted, Check.new(use.line, cursor, "references", "declaration, use")},
      "hover"      => {shifted, Check.new(use.line, cursor, "hover.type", "Int32")},
    }
    measure_group(session, phase, probes)
  end

  def self.run(name : String, command : Array(String), logs : Bool, delay : Time::Span, output : IO = STDOUT) : Nil
    log = logs ? ServerLog.new(name, STDERR) : nil
    run = new(command, delay, log)
    begin
      run.exercise
    ensure
      run.results.each do |key, status|
        elapsed = run.timings[key]?
        output.puts "#{name} #{key}: #{status}#{elapsed ? " #{elapsed.round(2)}ms" : ""}"
      end
    end
  ensure
    log.try(&.finish)
  end
end
