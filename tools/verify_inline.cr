require "../src/fixture"

# Execute only the checked-in example and its handwritten expected lines.
# No language server participates in this check.
%w[protocol/inline language/flow/inline_narrowing].each do |name|
  path = "fixtures/#{name}.cr"
  fixture = Fixture.new(path, File.read(path))

  {"original" => false, "completed" => true}.each do |variant, completed|
    lines = fixture.text.lines
    fixture.checks.each do |check|
      line = lines[check.line]
      if check.feature == "inlineValue"
        lines[check.line] += "\nunless #{check.item_name} == #{check.item_expectation}\n  raise \"Unexpected #{check.item_name}\"\nend"
      elsif completed
        lines[check.line] = line[0, line.size - line.lstrip.size] + check.expected
      end
    end

    File.tempfile("inline", ".cr") do |file|
      File.write(file.path, lines.join('\n') + "\n")
      output = IO::Memory.new
      status = Process.run("crystal", ["run", file.path], output: output, error: :inherit)
      unless status.success?
        abort "Inline fixture failed: #{variant}"
      end

      puts "#{name} #{variant}: #{output.to_s.lines.join(", ")}"
    end
  end
end
