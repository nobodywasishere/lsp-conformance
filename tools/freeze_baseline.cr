require "./baseline"

commands = Hash(String, Array(String)).from_json(File.read("servers.json"))

# A baseline records language servers only.
commands.reject!("crystal", "words")

runs = ARGV.map { |path| JSON.parse(File.read(path)) }
print Baseline.new(runs, Project.load_all, commands).render
