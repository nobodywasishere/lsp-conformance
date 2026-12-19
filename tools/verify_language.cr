require "../src/fixture"

# Keep compiler checks separate from LSP fixture validation. These examples
# must compile independently, including the ones about FFI and primitives.
# A generic type comparison avoids accepting subtypes or numeric conversions.
PROBE = <<-'CRYSTAL'
  struct ConformanceProbe(T, U)
    def self.check
      {% unless T == U %}
        {% raise "Expected #{U}, got #{T}" %}
      {% end %}
    end
  end
  CRYSTAL

paths = Dir.glob("fixtures/language/**/*.cr").sort

if paths.empty?
  abort "Run from the repository root"
end

probes = 0
failures = 0

paths.each do |path|
  file = Fixture.new(path, File.read(path))
  lines = file.text.lines

  file.checks.select(&.assertion.==("hover.type")).each do |check|
    line = lines[check.line]
    match = line.match(/\A(\s*)p (\w+)\z/)

    unless match && check.character == match[1].size + 2
      abort "#{path}:#{check.line + 1}: put hover.type under the identifier in `p variable`"
    end

    lines[check.line] += "; ConformanceProbe(typeof(#{match[2]}), #{check.expected}).check"
    probes += 1
  end

  File.tempfile(File.basename(path, ".cr"), ".cr") do |tmp|
    File.write(tmp.path, "#{PROBE}\n#{lines.join('\n')}\n")
    result = Process.run("crystal", ["build", "--no-codegen", tmp.path], error: :inherit)

    unless result.success?
      STDERR.puts "Failed: #{path}"
      failures += 1
    end
  end
end

puts "#{paths.size} files, #{probes} type probes, #{failures} failed files"

unless failures.zero?
  exit 1
end
