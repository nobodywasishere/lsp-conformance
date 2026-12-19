require "./check"

class Fixture
  getter path : String
  getter text : String
  getter checks = [] of Check
  getter labels = {} of String => Label
  getter project : String

  MARKER = /^[ \t]*#[ \t]*(\^|@0\b)/

  def initialize(@path : String, source : String, @project : String = "") : Nil
    output = IO::Memory.new
    line = -1
    code = ""

    source.lines(chomp: false).each_with_index do |raw, index|
      row = raw.chomp

      if marker = row.match(MARKER)
        column = marker[1] == "^" ? row.index!('^') : 0
        parse_marker(row[marker.end..].strip, code, line, column)
        output << raw[row.size..]
      else
        code, line = row, index
        output << raw
      end
    rescue ex
      raise "#{path}:#{index + 1}: #{ex.message}"
    end

    @text = output.to_s
  end

  private def parse_marker(body, code, line, column)
    key, _, value = body.partition(':')

    if value.blank?
      raise "Expected assertion: value"
    end

    if line < 0 || code.blank? || column > code.size
      raise "Invalid cursor"
    end

    position = code[0, column].to_utf16.size
    check = Check.new(line, position, key.strip, value.strip)
    check.validate(code[column..])

    if check.assertion == "label"
      add_label(check, code, column)
    else
      checks << check
    end
  end

  private def add_label(check, code, column)
    name = check.expected

    if labels.has_key?(name)
      raise "Duplicate label #{name}"
    end

    if code[0, column].matches?(/[\p{L}\p{N}_@]\z/)
      raise "Label must start an identifier"
    end

    token = code[column..].match(/\A@{0,2}[\p{L}_][\p{L}\p{N}_]*[?!]?/) || raise "Invalid identifier"
    labels[name] = Label.new(check.line, check.character, token[0].to_utf16.size)
  end
end

class Project
  getter name : String
  getter files : Array(Fixture)

  def initialize(@name : String, @files : Array(Fixture)) : Nil
  end

  def self.load_all : Array(Project)
    files = Dir.glob("fixtures/**/*.cr").sort.map do |path|
      folder = path.match(%r{\Afixtures/projects/([^/]+)/})
      Fixture.new(path, File.read(path), folder ? folder[1] : "")
    end

    files.group_by(&.project).map do |name, group|
      project = new(name, group)
      project.validate
      project
    end
  end

  def validate : Nil
    if files.all?(&.checks.empty?)
      raise "#{name}: no assertions"
    end

    if name.empty?
      files.each do |file|
        if file.checks.empty?
          raise "#{file.path}: no assertions"
        end

        validate_labels([file])
      end
    else
      validate_labels(files)
    end
  end

  private def validate_labels(group)
    labels = Set(String).new

    group.each do |file|
      file.labels.each_key do |key|
        unless labels.add?(key)
          raise "#{file.path}: duplicate label #{key}"
        end
      end
    end

    group.each do |file|
      file.checks.select(&.location_check?).each do |check|
        check.names.each do |key|
          unless labels.includes?(key)
            raise "#{file.path}:#{check.line + 1}: unresolved label #{key}"
          end
        end
      end
    end
  end
end
