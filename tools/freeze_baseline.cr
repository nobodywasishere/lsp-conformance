require "./baseline"

commands = Hash(String, Array(String)).from_json(File.read("servers.json"))
commands.delete("crystal")
runs = ARGV.map { |path| JSON.parse(File.read(path)) }
print Baseline.new(runs, Project.load_all, commands).render
