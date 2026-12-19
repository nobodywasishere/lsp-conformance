require "../src/fixture"

# Compile each negative example in isolation. A failure elsewhere in the
# file, or a second failure after the repair, is not a passing control.
paths = Dir["fixtures/errors/*.cr"].sort
if paths.empty?
  abort "No error fixtures found"
end

paths.each do |path|
  file = Fixture.new(path, File.read(path))
  edit = file.edit || abort "#{path}: missing repair"
  after = file.after_checks.first
  before = after.baseline(file.checks)
  unless before.expected == "error" && after.operator.in?("empty", "noErrors")
    abort "#{path}: expected an error and a clean report after the repair"
  end

  File.tempfile("negative", ".cr") do |tmp|
    File.write(tmp.path, file.text)
    errors = IO::Memory.new
    args = ["build", "--no-codegen", "--format", "json", tmp.path]
    if Process.run("crystal", args, error: errors).success?
      abort "#{path}: invalid example compiled"
    end

    diagnostics = JSON.parse(errors.to_s).as_a
    unless diagnostics.any? { |item| item["line"] == before.line + 1 && File.realpath(item["file"].as_s) == File.realpath(tmp.path) }
      abort "#{path}: expected an error on line #{before.line + 1}, got #{diagnostics}"
    end

    repaired = edit.change(file.text, false, false)[:text]
    file.checks.select(&.assertion.==("codeAction.fix")).each do |fix|
      lines = file.text.lines
      lines[fix.line] = fix.expected
      unless lines == repaired.lines
        abort "#{path}: expected quick fix differs from the repair"
      end
    end

    File.write(tmp.path, repaired)
    unless Process.run("crystal", args, error: :inherit).success?
      abort "#{path}: repair failed to compile"
    end
  end
end

puts "#{paths.size} errors on marked lines, all repairs compiled"
