require "json"

struct Label
  getter line : Int32
  getter column : Int32
  getter width : Int32

  def initialize(@line : Int32, @column : Int32, @width : Int32) : Nil
  end
end

struct Check
  getter line : Int32
  getter character : Int32
  getter assertion : String
  getter expected : String

  def initialize(@line : Int32, @character : Int32, @assertion : String, @expected : String) : Nil
  end

  def feature : String
    assertion.partition('.').first
  end

  def operator : String
    assertion.rpartition('.').last
  end

  def names : Array(String)
    if feature == "rename"
      rename_targets.map(&.partition('=').first.strip)
    else
      expected.split(',').map(&.strip)
    end
  end

  def replacement : String
    expected.partition("->").first.strip
  end

  private def rename_targets
    expected.partition("->").last.split(',').map(&.strip)
  end

  def replacement_for(name : String) : String
    rename_targets.each do |entry|
      key, separator, value = entry.partition('=')

      if key.strip == name && !separator.empty?
        return value.strip
      end
    end

    replacement
  end

  def validate(source : String) : Nil
    case assertion
    when "label"
      unless expected.matches?(/\A[a-zA-Z_]\w*\z/)
        raise "Invalid label"
      end

      unless source.matches?(/\A[\p{L}_@]/)
        raise "Label must point at an identifier"
      end
    when "hover", "hover.type", "hover.signature", "hover.documentation", "hover.docs",
         "hover.includes", "hover.excludes", "hover.equals"
      return
    when "definition", "references", "completion",
         "definition.includes", "definition.excludes",
         "references.includes", "references.excludes",
         "completion.includes", "completion.excludes"
      validate_names
    when "rename" then validate_rename
    when "hover.empty", "definition.empty", "references.empty", "completion.empty"
      unless expected == "true"
        raise "Expected true"
      end
    else
      raise "Unknown assertion #{assertion}"
    end
  end

  private def validate_rename
    unless expected.matches?(/\A[a-zA-Z_]\w*\s*->\s*\S/)
      raise "Expected new_name -> labels"
    end

    rename_targets.each do |entry|
      unless entry.matches?(/\A\w+(\s*=\s*[^=,\s][^=,]*)?\z/)
        raise "Invalid rename target #{entry}"
      end
    end

    validate_names
  end

  private def validate_names
    values = names

    if values.any?(&.empty?)
      raise "Empty list item"
    end

    unless values.uniq == values
      raise "Duplicate list item"
    end

    if feature != "completion" && !values.all?(&.matches?(/\A[a-zA-Z_]\w*\z/))
      raise "Invalid location label"
    end
  end

  def location_check? : Bool
    feature.in?("definition", "references", "rename") && operator != "empty"
  end

  def match_set(actual : Array(String), wanted : Array(String)) : String
    if operator == "empty"
      return actual.empty? ? "pass" : "wrong"
    end

    if actual.empty?
      return "missing"
    end

    matches_set?(actual, wanted) ? "pass" : "wrong"
  end

  private def matches_set?(actual, wanted)
    case operator
    when "includes" then (wanted - actual).empty?
    when "excludes" then (wanted & actual).empty?
    else                 actual.to_set == wanted.to_set
    end
  end

  def self.parse(text : String) : Array(Check)
    checks = [] of Check
    source = ""
    line = -1
    text.lines.each_with_index do |row, i|
      if row.matches?(/^\s*#\s*\^/)
        match = row.match(/^\s*#\s*\^\s*(hover|definition):\s*(\S.*)$/) || raise "Invalid check: #{row}"
        column = row.index!('^')
        raise "Invalid cursor: #{row}" unless source[column]?
        expected = match[2].strip
        raise "Invalid line: #{row}" if match[1] == "definition" && expected.to_i <= 0
        checks << new(line, source[0, column].to_utf16.size, match[1], expected)
      else
        source, line = row, i
      end
    end
    raise "No checks in fixture" if checks.empty?
    checks
  end

  def judge(result : JSON::Any, uri : String) : String
    return "missing" if result.raw.nil?
    return judge_hover(result["contents"]) if feature == "hover"

    locations = result.as_a? || [result]
    return "missing" if locations.empty?
    correct = locations.all? do |location|
      target = (location["targetUri"]? || location["uri"]).as_s
      range = location["targetSelectionRange"]? || location["range"]
      target == uri && range["start"]["line"].as_i + 1 == expected.to_i
    end
    correct ? "pass" : "wrong"
  end

  private def judge_hover(contents : JSON::Any) : String
    text = (contents.as_a? || [contents]).map { |part| part.as_s? || part["value"].as_s }.join("\n")
    return "missing" if text.blank?
    text.matches?(/(?<!\w)#{Regex.escape(expected)}(?!\w)/) ? "pass" : "wrong"
  end
end
