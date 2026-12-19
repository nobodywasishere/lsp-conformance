require "../src/target_fixture"
require "./privacy_verifier"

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

unless ARGV.empty? || ARGV == ["--targets-only"] || ARGV == ["--privacy-only"]
  abort "Usage: crystal run tools/verify_language.cr -- [--targets-only|--privacy-only]"
end

paths = Dir.glob("fixtures/language/**/*.cr").sort

if paths.empty?
  abort "Run from the repository root"
end

probes = 0
failures = 0

targets = ARGV.includes?("--privacy-only") ? {} of String => Fixture : TargetFixture.load
unless ARGV.empty?
  paths.clear
end
examples = [] of Tuple(Fixture, String?)
paths.each { |path| examples << {Fixture.new(path, File.read(path)), nil} }
targets.each { |triple, file| examples << {file, triple} }
privacy = "#{PrivacyVerifier::ROOT}/main.cr"
unless ARGV.includes?("--targets-only")
  examples << {Fixture.new(privacy, File.read(privacy)), nil}
end

examples.each do |file, triple|
  path = file.path
  lines = file.text.lines

  file.checks.select(&.assertion.==("hover.type")).each do |check|
    line = lines[check.line]
    match = line.match(/\A(\s*(?:p|puts) )(\w+)( (?:if|unless) .+)?\z/)

    unless match && check.character == match[1].size
      abort "#{path}:#{check.line + 1}: put hover.type under the identifier in `p variable` or `puts variable`"
    end

    # The probe must see the same narrowing as the guarded identifier.
    probe = "ConformanceProbe(typeof(#{match[2]}), #{check.expected}).check"
    if suffix = match[3]?
      lines[check.line] = "(#{match[1]}#{match[2]}; #{probe})#{suffix}"
    else
      lines[check.line] += "; #{probe}"
    end
    probes += 1
  end

  instrumented = "#{PROBE}\n#{lines.join('\n')}\n"
  if path == privacy
    PrivacyVerifier.verify(file, instrumented)
    next
  end

  File.tempfile(File.basename(path, ".cr"), ".cr") do |tmp|
    File.write(tmp.path, instrumented)
    args = ["build", "--no-codegen"]
    if triple
      args.concat(["--cross-compile", "--target", triple])
    end
    result = Process.run("crystal", args << tmp.path, error: :inherit)
    if triple
      puts "#{triple}: #{file.checks.map(&.expected).join(", ")} — #{result.success? ? "pass" : "failed"}"
    end

    unless result.success?
      STDERR.puts "Failed: #{path}"
      failures += 1
    end
  end
end

puts "#{examples.size} source configurations, #{targets.size} cross-target builds, #{probes} type probes, #{failures} failed builds"

unless failures.zero?
  exit 1
end
