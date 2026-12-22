require "./behavior_run"
require "./runner"
require "./sessions"
require "./wire_examples"
require "./wire_run"
require "./lifecycle_run"
require "./compliance_run"
require "option_parser"

tree_rss = true
json_path = nil
verbose = false
validate = false
check_only = false
server_logs = false
wire = false
lifecycle = false
compliance = false
behavior = false
replay_delay = nil
jobs = nil

OptionParser.parse do |options|
  options.banner = "Usage: lsp-conformance [options] [server ...]"
  options.separator "\nUse crystal to run compiler tools on fixture snapshots (opt-in, no LSP timing rounds)."
  options.on("-v", "--verbose", "Show each workspace, assertion and semantic edit") { verbose = true }
  options.on("--validate", "Validate fixtures without starting any servers") { validate = true }
  options.on("--check", "Run baseline and semantic checks without timing rounds") { check_only = true }
  options.on("--jobs N", "Run this many --check sessions at once (default 4)") do |value|
    jobs = value.to_i?.try { |count| count > 0 ? count : nil } || abort "Expected a positive number of jobs"
  end

  options.on("--server-rss", "Leave child processes out of sampled RSS") { tree_rss = false }
  options.on("--json PATH", "Export LSP --check results to a new JSON file") { |path| json_path = path }
  options.on("--behavior", "Compare opening, replay, navigation, edits and fresh sessions") { behavior = true }
  options.on("--replay-delay MS", "Wait before behavior replays (default 3000 ms)") do |value|
    ms = value.to_i?
    unless ms && ms >= 0
      abort "Expected a nonnegative replay delay in milliseconds"
    end

    replay_delay = ms.milliseconds
  end

  options.on("--wire", "Probe LSP response shapes separately from semantic scores") { wire = true }
  options.on("--lifecycle", "Exercise registrations and workspace lifecycle events") { lifecycle = true }
  options.on("--compliance", "Score message ordering, errors, negotiation and shutdown") { compliance = true }
  options.on("--server-logs", "Show server stderr prefixed by server name") { server_logs = true }

  options.on("-h", "--help", "Show this help") do
    puts options
    exit
  end

  options.invalid_option { |flag| abort "Unknown option: #{flag}" }
end

if replay_delay && !behavior
  abort "--replay-delay requires --behavior"
end

if behavior && (wire || lifecycle || compliance || check_only || validate || !tree_rss || json_path || ARGV.includes?("crystal"))
  abort "--behavior runs independently with language servers only"
end

if jobs && !check_only
  abort "--jobs requires --check. Concurrent sessions would distort timings."
end

if path = json_path
  if !check_only || wire || lifecycle || compliance || validate || ARGV.includes?("crystal")
    abort "--json requires an LSP --check run"
  end

  if File.exists?(path)
    abort "Output already exists: #{path}"
  end

  export = RunExport.new(tree_rss)
end

begin
  LifecycleFixture.validate
  behavior_files = BehaviorRun.fixtures
  RefreshRun.validate
  ContentRun.sources
  ConfigurationRun.documents(Dir.current)
  projects = Project.load_all
rescue ex
  abort "Invalid fixture: #{ex.message}"
end

if projects.empty?
  abort "No fixtures; run from the repository root"
end

if validate
  puts "#{behavior_files.size} behavior sources validated"
  examples = WireExamples.new
  puts "#{examples.model.methods.size} LSP wire examples validated"
  puts "#{LifecycleFixture::SOURCES.size} lifecycle sources validated"
  puts "#{Client::REFRESH.size} refresh scenarios validated"
  puts "1 virtual document and refresh pair validated"
  puts "2 configuration scopes validated"
  puts "#{TargetFixture.load.size} Crystal target profiles validated"
  files = projects.flat_map(&.files)
  edits = files.sum(&.after_checks.size)
  support = projects.sum(&.support_files.size)
  checks = files.flat_map(&.checks)
  features = checks.group_by(&.feature)
  puts "#{files.size} Crystal files, #{support} supporting files, " \
       "#{checks.size} baseline assertions, #{features.size} LSP methods, " \
       "#{edits} semantic edits, #{projects.size} workspaces"

  if verbose
    features.keys.sort!.each do |feature|
      puts "#{Protocol.method(feature)}: #{features[feature].size}"
    end
  end

  exit
end

servers = Hash(String, Array(String)).from_json(File.read("servers.json"))
names = ARGV.empty? ? servers.keys - ["crystal"] : ARGV
if (wire || lifecycle || compliance) && names.includes?("crystal")
  abort "crystal runs compiler tools only. Omit --wire, --lifecycle and --compliance."
end

names.each do |name|
  unless servers.has_key?(name)
    abort "Unknown server: #{name}"
  end
end

report = Report.new(verbose: verbose, check_only: check_only, tree_rss: tree_rss)
failed = false

runs = [] of Sessions

names.each do |name|
  command = servers[name]

  executable = Process.find_executable(command.first)
  export.try &.server(name, command, executable)

  unless executable
    puts "#{name}: not installed"

    unless ARGV.empty?
      failed = true
    end

    next
  end

  if verbose
    puts "\n#{name} (#{command.join(" ")})"
  end

  command = [File.expand_path(executable)] + command.skip(1)

  if wire || lifecycle || compliance || behavior
    begin
      if behavior
        delay = replay_delay
        BehaviorRun.run(name, command, server_logs, delay || 3.seconds)
      elsif compliance
        ComplianceRun.run(name, command, server_logs)
      elsif lifecycle
        LifecycleRun.run(name, command, server_logs)
      else
        WireRun.run(name, command, verbose, server_logs)
      end
    rescue ex
      STDERR.puts "#{name}: #{ex.message}"
      failed = true
    end
    next
  end

  sessions = Sessions.new(name, command, projects, report, server_logs ? STDERR : nil, export)
  if check_only
    requested = jobs
    unless sessions.run(requested || 4)
      failed = true
    end
  else
    runs << sessions
  end
end

unless Sessions.interleave(runs)
  failed = true
end

if wire || lifecycle || compliance || behavior
  exit(failed ? 1 : 0)
end

if path = json_path
  export.try &.write(path, failed || report.empty?)
end

if report.empty?
  abort "No completed runs"
end

report.print

if failed
  exit 1
end
