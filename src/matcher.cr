require "./check"
require "./editor_results"
require "./text_edits"
require "./document_items"
require "./color_checks"
require "./monikers"
require "./inline_checks"

module Matcher
  def self.judge(check : Check, result : JSON::Any, documents : Array(Document),
                 current : Document? = nil, caps : JSON::Any? = nil) : String
    if check.feature == "willSaveWaitUntil"
      return TextEdits.save(check, result, current || documents.first)
    end

    if result.raw.nil?
      if check.feature == "diagnostic"
        return "wrong"
      end

      return check.operator == "empty" ? "pass" : "missing"
    end

    if check.search_item?
      return SearchItems.judge(check, result, documents)
    end

    if check.feature.in?("documentLink", "codeLens")
      return DocumentItems.judge(check, result, documents)
    end

    if EditorResults::FEATURES.includes?(check.feature)
      return EditorResults.judge(check, result, current || documents.first?, caps)
    end

    document_result(check, result, current, documents)
  rescue KeyError | TypeCastError | IndexError | OverflowError
    # A malformed result should fail this check without losing the session.
    "wrong"
  end

  private def self.document_result(check, result, current, documents)
    case check.feature
    when "inlineCompletion", "inlineValue"
      InlineChecks.judge(check, result, current || documents.first)
    when "moniker"
      Monikers.judge(check, result)
    when "documentColor", "colorPresentation"
      ColorChecks.judge(check, result, current || documents.first)
    when "formatting", "rangeFormatting", "rangesFormatting", "onTypeFormatting"
      TextEdits.formatting(check, result, current || documents.first)
    when "codeAction"
      TextEdits.quick_fix(check, result, current || documents.first)
    else
      basic_result(check, result, documents)
    end
  end

  private def self.basic_result(check, result, documents)
    case check.feature
    when "hover"
      hover(check, result["contents"])
    when "completion"
      items = result.as_a? || result["items"].as_a
      labels = items.map { |item| EditorResults.completion_name(item["label"].as_s) }
      if check.operator == "visible"
        return visibility(check, labels, items, result)
      end
      check.match_set(labels, check.names)
    when "rename"
      TextEdits.rename(check, result, documents)
    else
      actual = locations(result, documents, check.feature)
      wanted = check.location_check? ? targets(documents, check.names) : [] of String
      check.match_set(actual, wanted)
    end
  end

  private def self.visibility(check, labels, items, result)
    # A descriptive label can differ from the identifier actually inserted.
    items.each do |item|
      insertion = item["textEdit"]?.try(&.["newText"]?) || item["insertText"]?
      if insertion
        labels << EditorResults.completion_name(insertion.as_s)
      end
    end
    unless (labels & check.names).empty?
      return "wrong"
    end
    if result.as_h?.try(&.["isIncomplete"]?) == true
      return "unobserved"
    end
    labels.includes?(check.item_name) ? "pass" : "missing"
  end

  private def self.hover(check, contents)
    parts = contents.as_a? || [contents]
    text = parts.map { |part| part.as_s? || part["value"].as_s }.join("\n").strip

    if check.operator == "empty"
      return text.empty? ? "pass" : "wrong"
    end

    if text.empty?
      return "missing"
    end

    matches_hover?(check, text) ? "pass" : "wrong"
  end

  private def self.matches_hover?(check, text)
    expected = check.expected

    case check.operator
    when "equals"   then return text == expected
    when "excludes" then return !text.includes?(expected)
    when "includes", "hover"
      return text.includes?(expected)
    end

    signature, docs = hover_sections(text.gsub("\r\n", "\n"))
    inferred = nil

    # Only a standalone return annotation immediately after a method
    # signature counts. Never search the documentation for a type.
    if method_signature?(signature) && (arrow = docs.match(/\A→[ \t]+`([^`\n]+)`[ \t]*(?:\n|\z)/))
      inferred = arrow[1]
      docs = docs[arrow.end..].strip
    end

    case check.operator
    when "type"      then same_type?(hover_type(signature) || inferred, expected)
    when "signature" then matches_signature?(signature, expected)
    else                  docs.includes?(expected)
    end
  end

  # A bare union can be printed in any order. Limit normalization to
  # simple names: nested unions, proc parameters and generics have their
  # own grouping rules and cannot safely be split on every pipe.
  private def self.same_type?(actual, expected)
    unless actual
      return false
    end

    if actual == expected || expanded_type(actual) == expanded_type(expected)
      return true
    end

    wanted = union_members(expected)
    !wanted.nil? && wanted == union_members(actual)
  end

  private def self.expanded_type(type)
    unless type.includes?('"') || type.includes?('\'')
      type = type.gsub(/\s*,\s*/, ", ").gsub(/\s*\|\s*/, " | ")
      if type.includes?('(') && !type.includes?("->")
        type = normalize_arguments(type)
      end
    end

    if fixed = type.match(/\A([A-Z]\w*(?:::[A-Z]\w*)*)\[(\d+)\]\z/)
      return "StaticArray(#{fixed[1]}, #{fixed[2]})"
    end

    if pointer = type.match(/\A([A-Z]\w*(?:::[A-Z]\w*)*)\*\z/)
      return "Pointer(#{pointer[1]})"
    end

    # Do not treat a named tuple or a quoted key as a positional tuple.
    if type.includes?('{') && type.matches?(/\A[\w\s{},()]+\z/)
      return type.gsub("{", "Tuple(").gsub("}", ")").gsub(/,\s*/, ", ")
    end

    if proc_type = type.match(/\A((?:[A-Z]\w*(?:,\s*[A-Z]\w*)*)?)\s*->\s*([A-Z]\w*)\z/)
      types = proc_type[1].split(',', remove_empty: true).map(&.strip)
      types << proc_type[2]
      return "Proc(#{types.join(", ")})"
    end

    type
  end

  # Match a complete simple argument between delimiters, never a fragment
  # of a larger union. Nested generic constructors retain their structure.
  private def self.normalize_arguments(type)
    type.gsub(/(?<=\(|, )([A-Z][\w: ?|]*|\([A-Z][\w: ?|]*\))(?=[,)])/) do |argument, match|
      members = union_members(match[1].strip)
      if members
        members.to_a.sort!.join(" | ")
      else
        argument
      end
    end
  end

  private def self.union_members(type)
    if type.starts_with?('(') && type.ends_with?(')')
      type = type[1...-1].strip
    end

    members = type.split('|').map(&.strip)

    unless members.all?(&.matches?(/\A(?:::)?[A-Z]\w*(?:::[A-Z]\w*)*\??\z/))
      return
    end

    names = members.map(&.rchop('?')).to_set

    if members.any?(&.ends_with?('?'))
      names << "Nil"
    end

    names
  end

  private def self.hover_sections(text)
    if fence = text.match(/\A```[^\n]*\n([\s\S]*?)\n```(?=\n|\z)/)
      {fence[1].strip, text[fence.end..].strip}
    else
      signature, _, docs = text.partition('\n')
      {signature.strip.sub(/\A`([^`]+)`\z/, "\\1"), docs.strip}
    end
  end

  # Crystal API notation uses Owner#method, Owner.method or ::#method.
  RECEIVER = /\A(?:(?:::)?[A-Z]\w*(?:::[A-Z]\w*)*(?:\([^()\n]*\))?[#.]|::#)/

  private def self.method_signature?(signature)
    !signature.includes?('\n') && (signature.starts_with?("def ") || signature.matches?(RECEIVER))
  end

  private def self.matches_signature?(signature, expected)
    unless method_signature?(signature) && method_signature?(expected)
      return signature == expected
    end

    wanted = expected.lchop("def ")
    actual = signature.lchop("def ")

    if owner = wanted.match(RECEIVER)
      unless actual.starts_with?(owner[0])
        return false
      end
    end

    method_body(actual) == method_body(wanted)
  end

  private def self.method_body(name)
    name.sub(RECEIVER, "").sub(/\A(\w+[?!]?)\(\)(?= : |\z)/, "\\1")
  end

  private def self.hover_type(signature)
    # Only consider a trailing type, never an argument type or prose.
    line = signature.lines.first? || ""
    depth = 0

    line.each_char_with_index do |char, index|
      case char
      when '(', '{', '[' then depth += 1
      when ')', '}', ']' then depth -= 1
      when ':'
        if depth.zero? && line[index + 1]?.try(&.whitespace?)
          return line[index + 1..].strip
        end
      end
    end

    # A bare metaclass looks like an owner-qualified method signature.
    if line.matches?(/\A(?:::)?[A-Z]\w*(?:::[A-Z]\w*)*(?:\(.+\))?\.class\z/)
      return line
    end

    if !method_signature?(line) && line.matches?(/\A(?:[A-Z]|::|\{|\()/)
      line
    end
  end

  private def self.targets(documents, names)
    names.map do |name|
      doc = documents.find(&.labels.has_key?(name)) || raise "Unresolved label #{name}"
      label = doc.labels[name]
      line = label.line + doc.offset
      "#{doc.uri}:#{line}:#{label.column}"
    end
  end

  private def self.position(point)
    "#{point["line"].as_i}:#{point["character"].as_i}"
  end

  private def self.locations(result, documents, feature)
    (result.as_a? || [result]).map do |item|
      uri = (item["targetUri"]? || item["uri"]).as_s
      range = item["targetSelectionRange"]? || item["range"]
      start = position(range["start"])
      if feature != "references" && !item["targetSelectionRange"]?
        if doc = documents.find { |candidate| candidate.uri == uri }
          start = declaration_start(doc, range) || start
        end
      end

      "#{uri}:#{start}"
    end
  end

  # Locations can select the whole declaration. Never infer a target
  # from a label in the body or from an ambiguous declaration line.
  private def self.declaration_start(doc, range)
    finish = range["end"]? || return
    line = range["start"]["line"].as_i
    column = range["start"]["character"].as_i
    labels = doc.labels.values.select do |label|
      label.line + doc.offset == line && column <= label.column &&
        {finish["line"].as_i, finish["character"].as_i} >= {line, label.column + label.width}
    end

    if labels.size == 1
      "#{line}:#{labels.first.column}"
    end
  end
end
