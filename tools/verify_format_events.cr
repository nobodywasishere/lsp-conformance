require "../src/fixture"

# Check only the local fixture and Crystal's formatter output. No server
# proposals are written to disk or supplied to the compiler.
%w[protocol/format_events protocol/save_clean language/methods/format_named].each do |name|
  path = "fixtures/#{name}.cr"
  fixture = Fixture.new(path, File.read(path))
  output = IO::Memory.new
  status = Process.run("crystal", ["tool", "format", "-"],
    input: IO::Memory.new(fixture.text), output: output, error: :inherit)
  unless status.success?
    abort "Could not format #{path}"
  end

  formatted = output.to_s
  fixture.checks.each do |check|
    lines = fixture.text.lines
    lines[check.line] = check.feature == "onTypeFormatting" ? check.item_expectation : check.expected
    unless formatted.rstrip == lines.join('\n').rstrip
      abort "#{path}: #{check.assertion} disagrees with crystal tool format"
    end
  end

  File.tempfile(File.basename(name), ".cr") do |tmp|
    [fixture.text, formatted].each do |source|
      File.write(tmp.path, source)
      unless Process.run("crystal", ["build", "--no-codegen", tmp.path], error: :inherit).success?
        abort "Failed to compile #{path}"
      end
    end
  end

  puts "#{name}: original and formatted source compiled, #{fixture.checks.size} expectations verified"
end
