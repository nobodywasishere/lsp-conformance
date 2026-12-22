require "json"
require "./type_name"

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
    if assertion == "completion.visible"
      item_expectation.split(',').map(&.strip)
    elsif assertion == "diagnostic.related"
      [item_name]
    elsif assertion == "workspaceSymbol.location"
      [item_expectation]
    elsif feature == "rename"
      rename_options.flat_map(&.keys).uniq!
    elsif feature == "implementation"
      location_options.flatten.uniq!
    else
      expected.split(',').map(&.strip)
    end
  end

  # Some answers are complete with or without indirect results. Each
  # alternative lists one acceptable set.
  def location_options : Array(Array(String))
    expected.split('|').map(&.split(',').map(&.strip))
  end

  def search_item? : Bool
    assertion.in?("completion.documentation", "workspaceSymbol.location")
  end

  def item_name : String
    expected.partition("->").first.strip
  end

  def item_expectation : String
    expected.partition("->").last.strip
  end

  def trigger : String
    item_name == "\\n" ? "\n" : item_name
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
    if search_item?
      validate_search
      return
    end

    if LOCATIONS.includes?(feature) || feature == "completion"
      validate_set
      return
    end

    case assertion
    when "label"
      validate_label(source)
    when "hover", "hover.type", "hover.signature", "hover.documentation", "hover.docs",
         "hover.includes", "hover.excludes", "hover.equals"
      validate_hover
    when "formatting", "rangeFormatting", "rangesFormatting", "codeAction.fix"
      unless character.zero? && source != expected
        raise "Use @0 and specify the changed line"
      end
    when "rename"      then validate_rename
    when "hover.empty" then validate_empty
    else                    validate_editor(source)
    end
  end

  private def validate_hover
    if operator == "type" && !TypeName.parse(expected)
      raise "Expected a Crystal type"
    end
  end

  private def validate_hint
    if operator == "type" ? TypeName.parse(expected).nil? : !expected.matches?(/\A[a-z_]\w*\z/)
      raise "Expected a Crystal type or a parameter name"
    end
  end

  private def validate_label(source)
    unless expected.matches?(/\A[a-zA-Z_]\w*\z/)
      raise "Invalid label"
    end

    unless source.matches?(/\A[\p{L}_@]/)
      raise "Label must point at an identifier"
    end
  end

  private def validate_search
    if item_name.empty? || item_expectation.empty?
      raise "Expected item name -> documentation or location label"
    end

    if location_check?
      validate_names
    end
  end

  private def validate_editor(source)
    case assertion
    when "documentSymbol.includes", "documentSymbol.excludes",
         "documentSymbol", "documentSymbol.empty"
      validate_set
    when "prepareRename", "selectionRange", "foldingRange", "documentLink", "moniker.same", "moniker.different"
      validate_names

      if names.size != 1
        raise "Expected one label"
      end
    when "signatureHelp.activeParameter"
      unless expected.to_i?.try(&.>=(0)) || expected.matches?(/\A[a-z_]\w*\z/)
        raise "Expected a parameter name or zero-based index"
      end
    when "inlayHint.type", "inlayHint.parameter" then validate_hint
    when "signatureHelp.includes", "workspaceSymbol",
         "semanticTokens", "semanticTokensRange", "semanticTokensDelta",
         "prepareCallHierarchy", "prepareTypeHierarchy",
         "incomingCalls", "outgoingCalls", "supertypes", "subtypes"
      return
    when "diagnostic", "publishDiagnostics", "workspaceDiagnostic"
      unless expected.in?("error", "warning", "information", "hint")
        raise "Expected a diagnostic severity"
      end
    when "prepareRename.empty", "signatureHelp.empty", "diagnostic.empty", "diagnostic.noErrors", "publishDiagnostics.empty",
         "workspaceDiagnostic.empty", "workspaceDiagnostic.noErrors"
      validate_empty
    else
      validate_item(source)
    end
  end

  def validate_inline(code : String, column : Int32) : Nil
    case assertion
    when "inlineCompletion", "inlineCompletion.automatic"
      unless column == code.size && expected.starts_with?(code.lstrip) && expected != code.lstrip
        raise "Mark the line end and specify the extended source line"
      end
    when "inlineValue"
      if code[0, column].matches?(/[\p{L}\p{N}_@]\z/) ||
         code[column..].match(/\A[\p{L}_][\p{L}\p{N}_]*/).try(&.[0]) != item_name ||
         !item_expectation.matches?(/\A-?\d+\z/)
        raise "Mark a local variable and specify name -> integer"
      end
    end
  end

  private def validate_item(source)
    case assertion
    when "diagnostic.related"
      validate_names
      unless item_expectation.in?("error", "warning", "information", "hint")
        raise "Expected source label -> diagnostic severity"
      end
    when "onTypeFormatting", "willSaveWaitUntil", "willSaveWaitUntil.unchanged"
      validate_format_event(source)
    when "inlineCompletion", "inlineCompletion.automatic", "inlineValue"
      return
    when "linkedEditingRange"
      validate_names
      if names.size < 2
        raise "Expected at least two linked ranges"
      end
    when "documentColor", "colorPresentation"
      unless source.matches?(/\A#(?:[0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})(?![0-9a-f])/i) &&
             expected.matches?(/\A#[0-9a-f]{6}(?:[0-9a-f]{2})?\z/i)
        raise "Mark a hex literal and expect #RRGGBB or #RRGGBBAA"
      end
    when "codeLens"
      unless expected == "actionable"
        raise "Expected actionable"
      end
    else
      raise "Unknown assertion #{assertion}"
    end
  end

  private def validate_format_event(source)
    if feature == "onTypeFormatting"
      if !source.empty? || trigger.size != 1 || item_expectation.empty?
        raise "Mark the line end and specify trigger -> formatted line"
      end
    elsif !character.zero? || (source == expected) != (operator == "unchanged")
      raise "Use @0 and specify the expected line; use .unchanged for clean source"
    end
  end

  private def validate_set
    if assertion == "completion.visible"
      validate_names
      if names.includes?(item_name) || !([item_name] + names).all?(&.matches?(/\A[a-zA-Z_]\w*[!?]?\z/))
        raise "Expected visible -> hidden, other_hidden with distinct identifiers"
      end
    elsif assertion == feature || assertion.in?("#{feature}.includes", "#{feature}.excludes")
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
    assertion.in?("workspaceSymbol.location", "diagnostic.related") ||
      (operator != "empty" && (LOCATIONS.includes?(feature) || feature.in?("rename", "prepareRename", "selectionRange", "foldingRange", "documentLink", "linkedEditingRange", "moniker")))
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
