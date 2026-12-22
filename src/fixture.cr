require "./semantic_edit"

class Fixture
  getter path : String
  getter text : String
  getter checks = [] of Check
  getter after_checks = [] of Check
  getter edit : SemanticEdit?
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

    if value.blank? && key.strip != "edit"
      raise "Expected assertion: value"
    end

    if line < 0 || code.blank? || column > code.size
      raise "Invalid cursor"
    end

    position = code[0, column].to_utf16.size

    if key.strip == "edit"
      if @edit || !body.includes?(':')
        raise "Expected one edit: replacement"
      end

      @edit = SemanticEdit.new(line, position, code[column..], value.strip)
      return
    end

    assertion = key.strip.lchop("after.")
    check = Check.new(line, position, assertion, value.strip)
    check.validate(code[column..])
    check.validate_inline(code, column)
    validate_trigger(check, code)

    if key.starts_with?("after.")
      if assertion == "label"
        raise "Labels must be stable across edits"
      end

      after_checks << check
    elsif check.assertion == "label"
      add_label(check, code, column)
    else
      checks << check
    end
  end

  private def validate_trigger(check, code)
    unless check.feature == "onTypeFormatting"
      return
    end

    unless check.trigger == "\n" || code.ends_with?(check.trigger)
      raise "The trigger must match the last typed character"
    end

    if code == check.item_expectation
      raise "Specify a changed line for on-type formatting"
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
  getter support_files : Array(String)

  # A standalone file is a program of its own. Opening it beside others
  # would let their declarations answer for it.
  getter? standalone : Bool

  def initialize(@name : String, @files : Array(Fixture),
                 @support_files : Array(String) = [] of String, @standalone : Bool = false) : Nil
  end

  def self.load_all : Array(Project)
    files = [] of Fixture
    support = Hash(String, Array(String)).new { |hash, key| hash[key] = [] of String }
    options = File::MatchOptions.glob_default | File::MatchOptions::DotFiles

    Dir.glob("fixtures/**/*", match: options).sort.each do |path|
      if File.symlink?(path) || !File.file?(path) || path.includes?("/.git/")
        next
      end

      folder = path.match(%r{\Afixtures/projects/([^/]+)/})

      if path.ends_with?(".cr")
        files << Fixture.new(path, File.read(path), folder ? folder[1] : "")
      elsif folder
        support[folder[1]] << path
      end
    end

    loose, grouped = files.partition(&.project.empty?)
    projects = loose.map do |file|
      new(file.path.lchop("fixtures/").rchop(".cr"), [file], standalone: true)
    end

    grouped.group_by(&.project).each do |name, group|
      projects << new(name, group, support[name])
    end

    projects.each(&.validate)
    projects
  end

  def destination(root : String, path : String) : String
    relative = path.lchop("fixtures/projects/#{name}/")
    destination = File.expand_path(relative, root)

    unless destination.starts_with?(root + File::SEPARATOR)
      raise "Fixture path outside workspace: #{path}"
    end

    Dir.mkdir_p(File.dirname(destination))
    destination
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
    validate_edit(group)
    labels = Set(String).new

    group.each do |file|
      file.labels.each_key do |key|
        unless labels.add?(key)
          raise "#{file.path}: duplicate label #{key}"
        end
      end
    end

    group.each do |file|
      (file.checks + file.after_checks).select(&.location_check?).each do |check|
        check.names.each do |key|
          unless labels.includes?(key)
            raise "#{file.path}:#{check.line + 1}: unresolved label #{key}"
          end

          if check.feature.in?("selectionRange", "foldingRange", "documentHighlight", "prepareRename", "linkedEditingRange") && !file.labels.has_key?(key)
            raise "#{file.path}: #{check.feature} requires a local label"
          end
        end

        if check.feature == "linkedEditingRange"
          validate_linked(file, check)
        elsif check.assertion == "diagnostic.related" && file.labels.has_key?(check.item_name)
          raise "#{file.path}: related diagnostic requires a different source document"
        end
      end
    end
  end

  private def validate_linked(file, check)
    labels = check.names.map { |name| file.labels[name] }
    unless labels.uniq.size == labels.size && labels.any? { |label| label.line == check.line && check.character.in?(label.column...(label.column + label.width)) }
      raise "#{file.path}: distinct linked ranges must include the cursor"
    end

    lines = file.text.lines
    texts = labels.map do |label|
      line = lines[label.line].to_utf16
      String.from_utf16(line[label.column, label.width])
    end

    unless texts.uniq.size == 1
      raise "#{file.path}: linked ranges must contain the same text"
    end
  end

  private def validate_edit(group)
    sources = group.select(&.edit)
    queries = group.select { |file| !file.after_checks.empty? }

    if sources.empty? && queries.empty?
      return
    end

    if sources.size != 1 || group.sum(&.after_checks.size) != 1
      raise "Expected one edit and one after assertion per fixture"
    end

    validate_pair(sources.first, queries.first)
  rescue ex
    raise "#{group.first.path}: #{ex.message}"
  end

  private def validate_pair(source, query)
    edit = source.edit || raise "Missing edit"
    target = query.after_checks.first
    before = target.baseline(query.checks)

    if source == query && edit.line == target.line && edit.column <= target.character
      validate_token_cursor(source, edit, target)
    end

    if source.labels.values.any? { |label| label.line == edit.line && label.column + label.width > edit.column }
      raise "#{source.path}: labels must be outside the edited suffix"
    end

    if before.feature == "rename" && before.replacement != target.replacement
      raise "#{query.path}: rename must request the same new name before and after"
    end
  end

  private def validate_token_cursor(source, edit, target)
    unless target.feature == "semanticTokensDelta"
      raise "#{source.path}: query must be outside the edited suffix"
    end

    offset = target.character - edit.column
    [edit.original, edit.replacement].each do |suffix|
      units = suffix.to_utf16
      if offset >= units.size || units[offset].in?(0xdc00..0xdfff)
        raise "#{source.path}: token cursor must point to a character in both versions"
      end
    end
  end
end
