require "file_utils"
require "../src/fixture"

module PrivacyVerifier
  ROOT = "fixtures/projects/file_privacy"

  def self.verify(main : Fixture, instrumented : String) : Nil
    library = Fixture.new("#{ROOT}/parcel.cr", File.read("#{ROOT}/parcel.cr"))
    hidden = main.checks.select(&.assertion.==("completion.visible")).flat_map(&.names).uniq!
    if hidden.empty?
      raise "Expected file-local declarations to verify"
    end

    root = File.tempname("privacy")
    Dir.mkdir(root)
    begin
      entry = File.join(root, "main.cr")
      source = File.join(root, "parcel.cr")
      File.write(source, library.text)
      File.write(entry, instrumented)
      compile(entry)

      calls = [] of String
      hidden.each do |name|
        expression = name[0].uppercase? ? name : "#{name}()"
        ["", "::"].each do |prefix|
          call = "p #{prefix}#{expression}"
          File.write(entry, "#{instrumented}#{call}\n")
          expect_inaccessible(entry, instrumented.count('\n') + 1, name)
          calls << call
        end
      end

      # Verify that every rejected expression is otherwise valid. Keep
      # same-named private helpers in the two files private throughout.
      public_source = library.text.lines.map do |line|
        declaration = line.match(/\Aprivate (?:class |def |macro )?(\w+)\b/)
        declaration && hidden.includes?(declaration[1]) ? line.lchop("private ") : line
      end
      File.write(source, public_source.join('\n'))
      File.write(entry, instrumented + calls.join('\n'))
      compile(entry)
      puts "File privacy: #{hidden.size} private names, #{calls.size} rejected lookups, #{calls.size} public controls passed"
    ensure
      FileUtils.rm_rf(root)
    end
  end

  private def self.compile(entry)
    unless Process.run("crystal", ["build", "--no-codegen", entry], error: :inherit).success?
      raise "File privacy: expected successful compilation"
    end
  end

  private def self.expect_inaccessible(entry, line, name)
    errors = IO::Memory.new
    args = ["build", "--no-codegen", "--format", "json", entry]
    if Process.run("crystal", args, error: errors).success?
      raise "File privacy: unexpected access to #{name}"
    end

    diagnostics = JSON.parse(errors.to_s).as_a
    matched = diagnostics.any? do |error|
      message = error["message"].as_s
      error["line"] == line && File.realpath(error["file"].as_s) == File.realpath(entry) &&
        message.includes?(name) && message.matches?(/undefined|private|not visible/i)
    end
    unless matched
      raise "Expected a visibility error for #{name} at line #{line}: #{errors}"
    end
  end
end
