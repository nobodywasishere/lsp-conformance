require "./runner"

begin
  projects = Project.load_all
rescue ex
  abort "Invalid fixture: #{ex.message}"
end

if projects.empty?
  abort "No fixtures; run from the repository root"
end

if ARGV == ["--validate"]
  files = projects.flat_map(&.files)
  puts "#{files.size} files, #{files.sum(&.checks.size)} assertions, #{projects.size} workspaces"
  exit
end

servers = Hash(String, Array(String)).from_json(File.read("servers.json"))
names = ARGV.empty? ? servers.keys : ARGV

names.each do |name|
  unless servers.has_key?(name)
    abort "Unknown server: #{name}"
  end
end

report = Report.new
failed = false

names.each do |name|
  command = servers[name]

  unless executable = Process.find_executable(command.first)
    puts "#{name}: not installed"

    unless ARGV.empty?
      failed = true
    end

    next
  end

  puts "\n#{name} (#{command.join(" ")})"
  command = [File.expand_path(executable)] + command.skip(1)

  projects.each do |project|
    Runner.run(name, command, project, report)
  rescue ex
    STDERR.puts "#{name} #{project.name}: #{ex.message}"
    failed = true
  end
end

if report.empty?
  abort "No completed runs"
end

report.print

if failed
  exit 1
end
