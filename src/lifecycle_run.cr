require "file_utils"
require "./lifecycle_symbols"
require "./lifecycle_fixture"
require "./notebook_run"
require "./folder_run"
require "./refresh_run"
require "./content_run"
require "./configuration_run"
require "./target_run"

class LifecycleRun
  getter results = {} of String => String
  @registry : Registrations
  @symbols : LifecycleSymbols

  def self.run(name : String, command : Array(String), logs : Bool = false, output : IO = STDOUT) : Nil
    root = File.tempname("lifecycle")
    Dir.mkdir(root)
    begin
      root = File.realpath(root)
      log = logs ? ServerLog.new(name, STDERR) : nil
      client = Client.new(command, root, log)
      run = new(client, root)
      run.exercise
      run.results.each { |method, status| output.puts "#{name} #{method}: #{status}" }
    ensure
      client.try(&.close)
      log.try(&.finish)
      FileUtils.rm_rf(root)
    end
  end

  def initialize(@client : Client, @root : String, @budget : Time::Span = 1.second) : Nil
    @registry = Registrations.new(@root)
    @client.registrations = @registry
    {FolderRun::FILE => "primary", ShowDocument::FILE => "display"}.each do |filename, source|
      path = File.join(@root, filename)
      text = LifecycleFixture.load(source).text
      File.write(path, text)
      @registry.display.remember(path, text)
    end
    caps = @client.initialize_server(@root)
    @symbols = LifecycleSymbols.new(@client, caps, @budget)
    @client.notify("initialized", {} of String => String)
    @client.dispatch_pending(250.milliseconds)
  end

  def exercise : Nil
    FolderRun.new(@client, @registry, @symbols, @root, results).exercise
    files
    NotebookRun.new(@client, @registry, @symbols, @root, results).exercise
    RefreshRun::SCENARIOS.each_key do |filename|
      RefreshRun.new(@client, @registry.capabilities, @root, results, @budget, filename).exercise
    end
    ContentRun.new(@client, @registry, @root, results, @budget).exercise
    ConfigurationRun.new(@client, @registry, @root, results, @budget).exercise
    TargetRun.new(@client, @registry, @root, results, @budget).exercise
    @registry.trace.exercise(@client, @registry.capabilities, @budget)
    @client.dispatch_pending(50.milliseconds)
    finish_progress
    @registry.trace.summarize(results)
    @registry.messages.summarize(results)
    results[ShowDocument::METHOD] = @registry.display.status
    results[ApplyEdit::METHOD] = @registry.edits.status
    settings = @registry.settings
    results[WorkspaceSettings::REQUEST] = if settings.rejected > 0
                                            "rejected"
                                          elsif settings.answered > 0
                                            "answered"
                                          else
                                            "unobserved"
                                          end
    results["workspace/workspaceFolders"] = @client.folder_queries > 0 ? "answered" : "unobserved"
    [Registrations::REGISTER, Registrations::UNREGISTER].each do |method|
      results[method] = if @registry.rejected[method] > 0
                          "rejected"
                        elsif @registry.accepted[method] > 0
                          "accepted"
                        else
                          "unobserved"
                        end
    end
  end

  private def finish_progress
    deadline = Time.instant + @budget
    while @registry.progress.pending?
      remaining = deadline - Time.instant
      if remaining <= Time::Span.zero
        break
      end
      @client.dispatch_pending(Math.min(25.milliseconds, remaining))
    end
    @registry.progress.summarize(results)
  end

  private def files
    fixture = LifecycleFixture.load("created")
    name = fixture.symbol
    source = File.join(@root, "src", "parcel.cr")
    target = File.join(@root, "src", "renamed parcel.cr")
    uri = Client.file_uri(source)
    moved = Client.file_uri(target)
    Dir.mkdir(File.dirname(source))

    # Keep initial index construction out of the change observation window.
    if @registry.file?("didCreate", source) || @registry.watched?(source, 1)
      @symbols.indexed?(name, uri, 10.seconds)
    end

    operation("Create", source, {files: [{uri: uri}]}, name, uri, nil) do
      File.write(source, fixture.text)
    end
    operation("Rename", source, {files: [{oldUri: uri, newUri: moved}]}, name, moved, uri) do
      File.rename(source, target)
    end
    operation("Delete", target, {files: [{uri: moved}]}, name, nil, moved) do
      File.delete(target)
    end
  end

  private def operation(kind, path, params, name, target, removed, &)
    will = "workspace/will#{kind}Files"
    interested = @registry.file?("did#{kind}", path) || !watched_changes(target, removed).empty?
    before = removed && interested && @symbols.indexed?(name, removed)
    results[will] = @registry.file?("will#{kind}", path) ? proposed_edits(will, params) : "unsupported"
    yield
    observe_change(kind, path, params, name, target, removed, before)
  end

  private def observe_change(kind, path, params, name, target, removed, before)
    # A registration can be revoked while processing the will request.
    did = "workspace/did#{kind}Files"
    registered = @registry.file?("did#{kind}", path)
    if registered
      @client.notify(did, params)
    end

    watched = watched_changes(target, removed)
    unless watched.empty?
      @client.notify(Registrations::WATCH, {changes: watched})
    end

    event = "#{Registrations::WATCH} (#{kind.downcase})"
    results[event] = watched.empty? ? "unsupported" : "sent"
    results[did] = "unsupported"
    if !registered && watched.empty?
      return
    end

    # Both notification forms can update the same index. Count the
    # observable state once, even when the server requested both.
    key = registered ? did : event
    if removed && !target && !before
      results[key] = "unobserved"
    else
      results[key] = @symbols.workspace(name, target, removed)
    end
  end

  private def watched_changes(target, removed)
    changes = [] of NamedTuple(uri: String, type: Int32)
    # The Delete watch bit is 4; the Deleted event type is 3.
    if removed && @registry.watched?(URI.decode(URI.parse(removed).path), 4)
      changes << {uri: removed, type: 3}
    end

    if target && @registry.watched?(URI.decode(URI.parse(target).path), 1)
      changes << {uri: target, type: 1}
    end

    changes
  end

  private def proposed_edits(method, params)
    result = @client.request(method, params)
    unless @registry.model.valid?(method, "result", result)
      return "invalid"
    end

    if result.raw.nil?
      return "pass"
    end

    # This fixture has no dependencies. Empty edits are equivalent to null.
    # Do not execute resource operations or write server-selected paths.
    changes = result["changes"]?.try(&.as_h.values) || [] of JSON::Any
    documents = result["documentChanges"]?.try(&.as_a) || [] of JSON::Any
    if changes.all?(&.as_a.empty?) && documents.all? { |entry| entry["edits"]?.try(&.as_a.empty?) }
      "pass"
    else
      "unapplied"
    end
  rescue Client::ResponseError
    "rpc-error"
  rescue Client::RequestTimeout
    "timeout"
  end
end
