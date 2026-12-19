require "json"

struct Label
  getter line : Int32
  getter column : Int32
  getter width : Int32

  def initialize(@line : Int32, @column : Int32, @width : Int32) : Nil
  end
end

struct Check
  LOCATIONS = %w[definition declaration typeDefinition implementation references documentHighlight]

  getter line : Int32
  getter character : Int32
  getter assertion : String
  getter expected : String

  def initialize(@line : Int32, @character : Int32, @assertion : String, @expected : String) : Nil
  end

  def feature : String
    assertion.partition('.').first
  end

  def baseline(checks : Array(Check)) : Check
    matches = checks.select do |check|
      check.line == line && check.character == character && check.feature == feature
    end

    if matches.size != 1
      raise "Expected one baseline #{feature} at line #{line + 1}, column #{character}"
    end

    if matches.first == self
      raise "After assertion must differ from baseline"
    end

    matches.first
  end

  def operator : String
    assertion.rpartition('.').last
  end

  def names : Array(String)
    if feature == "rename"
      rename_options.flat_map(&.keys).uniq!
    else
      expected.split(',').map(&.strip)
    end
  end

  def replacement : String
    expected.partition("->").first.strip
  end

  # Each alternative describes a complete workspace edit. Keep overrides
  # local to their alternative, even when the same label occurs in both.
  def rename_options : Array(Hash(String, String))
    expected.partition("->").last.split('|').map do |option|
      targets = {} of String => String

      option.split(',').each do |entry|
        name, separator, value = entry.strip.partition('=')
        name = name.strip
        text = separator.empty? ? replacement : value.strip

        if !name.matches?(/\A[a-zA-Z_]\w*\z/) || text.empty? || text.includes?('=')
          raise "Invalid rename target #{entry}"
        end

        if targets.has_key?(name)
          raise "Duplicate rename target #{name}"
        end

        targets[name] = text
      end

      targets
    end
  end

  def validate(source : String) : Nil
    if LOCATIONS.includes?(feature) || feature == "completion"
      validate_set
      return
    end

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
    when "formatting", "rangeFormatting", "rangesFormatting", "codeAction.fix"
      unless character.zero? && source != expected
        raise "Use @0 and specify the changed line"
      end
    when "rename"      then validate_rename
    when "hover.empty" then validate_empty
    else                    validate_editor
    end
  end

  private def validate_editor
    case assertion
    when "documentSymbol.includes", "documentSymbol.excludes",
         "documentSymbol", "documentSymbol.empty"
      validate_set
    when "prepareRename", "selectionRange", "foldingRange"
      validate_names

      if names.size != 1
        raise "Expected one label"
      end
    when "signatureHelp.activeParameter"
      unless expected.matches?(/\A\d+\z/) && expected.to_i?
        raise "Expected a zero-based parameter index"
      end
    when "signatureHelp.includes", "workspaceSymbol", "inlayHint.includes",
         "semanticTokens", "semanticTokensRange", "semanticTokensDelta",
         "prepareCallHierarchy", "prepareTypeHierarchy",
         "incomingCalls", "outgoingCalls", "supertypes", "subtypes"
      return
    when "diagnostic", "publishDiagnostics"
      unless expected.in?("error", "warning", "information", "hint")
        raise "Expected a diagnostic severity"
      end
    when "prepareRename.empty", "signatureHelp.empty", "diagnostic.empty", "publishDiagnostics.empty"
      validate_empty
    else
      raise "Unknown assertion #{assertion}"
    end
  end

  private def validate_set
    if assertion == feature || assertion.in?("#{feature}.includes", "#{feature}.excludes")
      validate_names
    elsif assertion == "#{feature}.empty"
      validate_empty
    else
      raise "Unknown assertion #{assertion}"
    end
  end

  private def validate_empty
    unless expected == "true"
      raise "Expected true"
    end
  end

  private def validate_rename
    unless expected.matches?(/\A[a-zA-Z_]\w*\s*->\s*\S/)
      raise "Expected new_name -> labels"
    end

    rename_options
  end

  private def validate_names
    values = names

    if values.any?(&.empty?)
      raise "Empty list item"
    end

    unless values.uniq == values
      raise "Duplicate list item"
    end

    if location_check? && !values.all?(&.matches?(/\A[a-zA-Z_]\w*\z/))
      raise "Invalid location label"
    end
  end

  def location_check? : Bool
    operator != "empty" && (LOCATIONS.includes?(feature) || feature.in?("rename", "prepareRename", "selectionRange", "foldingRange"))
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
end
