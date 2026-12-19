require "./runner"

fixtures = Fixture.load_all
abort "No fixtures; run from the repository root" if fixtures.empty?

servers = Hash(String, Array(String)).from_json(File.read("servers.json"))
names = ARGV.empty? ? servers.keys : ARGV
names.each do |name|
  abort "Unknown server: #{name}" unless servers.has_key?(name)
end

report = Report.new
failed = false

names.each do |name|
  command = servers[name]
  unless executable = Process.find_executable(command.first)
    puts "#{name}: not installed"
    failed = true unless ARGV.empty?
    next
  end

  puts "\n#{name} (#{command.join(" ")})"
  command = [File.expand_path(executable)] + command.skip(1)
  Runner.run(name, command, fixtures, report)
rescue ex
  STDERR.puts "#{name}: #{ex.message}"
  failed = true
end

abort "No completed runs" if report.empty?
report.print
exit 1 if failed
