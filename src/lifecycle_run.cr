require "file_utils"
require "./lifecycle_symbols"
require "./notebook_run"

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

  def initialize(@client : Client, @root : String, budget : Time::Span = 1.second) : Nil
    @registry = Registrations.new(@root)
    @client.registrations = @registry
    caps = @client.initialize_server(@root)
    @symbols = LifecycleSymbols.new(@client, caps, budget)
    @client.notify("initialized", {} of String => String)
    @client.dispatch_pending(250.milliseconds)
  end

  def exercise : Nil
    files
    NotebookRun.new(@client, @registry, @symbols, @root, results).exercise
    @client.dispatch_pending(50.milliseconds)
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

  private def files
    text = File.read("protocol/lifecycle/created.cr")
    name = text.lines.first.lchop("class ")
    source = File.join(@root, "src", "parcel.cr")
    target = File.join(@root, "src", "renamed parcel.cr")
    uri = Client.file_uri(source)
    moved = Client.file_uri(target)
    Dir.mkdir(File.dirname(source))

    operation("Create", source, {files: [{uri: uri}]}, name, uri, nil) do
      File.write(source, text)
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
    did = "workspace/did#{kind}Files"
    before = removed && @registry.file?("did#{kind}", path) && @symbols.indexed?(name, removed)
    results[will] = @registry.file?("will#{kind}", path) ? proposed_edits(will, params) : "unsupported"
    yield

    # A registration can be revoked while processing the will request.
    unless @registry.file?("did#{kind}", path)
      results[did] = "unsupported"
      return
    end

    @client.notify(did, params)
    if removed && !target && !before
      results[did] = "unobserved"
    else
      results[did] = @symbols.workspace(name, target, removed)
    end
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
