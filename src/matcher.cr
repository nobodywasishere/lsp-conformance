require "./check"
require "./editor_results"

module Matcher
  def self.judge(check : Check, result : JSON::Any, documents : Array(Document),
                 current : Document? = nil, caps : JSON::Any? = nil) : String
    if result.raw.nil?
      if check.feature == "diagnostic"
        return "wrong"
      end

      return check.operator == "empty" ? "pass" : "missing"
    end

    if EditorResults::FEATURES.includes?(check.feature)
      return EditorResults.judge(check, result, current || documents.first?, caps)
    end

    basic_result(check, result, documents)
  rescue KeyError | TypeCastError | IndexError | OverflowError
    # A malformed result should fail this check without losing the session.
    "wrong"
  end

  private def self.basic_result(check, result, documents)
    case check.feature
    when "hover"
      hover(check, result["contents"])
    when "completion"
      items = result.as_a? || result["items"].as_a
      check.match_set(items.map(&.["label"].as_s), check.names)
    when "rename"
      actual = edits(result)

      if actual.empty?
        return "missing"
      end

      matched = check.rename_options.any? do |option|
        actual.to_set == targets(documents, option.keys, option).to_set
      end

      matched ? "pass" : "wrong"
    else
      actual = locations(result)
      wanted = check.location_check? ? targets(documents, check.names) : [] of String
      check.match_set(actual, wanted)
    end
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

    if !method_signature?(line) && line.matches?(/\A(?:[A-Z]|::|\{|\()/)
      line
    end
  end

  private def self.targets(documents, names, replacements = nil)
    names.map do |name|
      doc = documents.find(&.labels.has_key?(name)) || raise "Unresolved label #{name}"
      label = doc.labels[name]
      line = label.line + doc.offset
      position = "#{doc.uri}:#{line}:#{label.column}"

      if replacements
        position += "-#{line}:#{label.column + label.width}=#{replacements[name]}"
      end

      position
    end
  end

  private def self.position(point)
    "#{point["line"].as_i}:#{point["character"].as_i}"
  end

  private def self.locations(result)
    (result.as_a? || [result]).map do |item|
      uri = (item["targetUri"]? || item["uri"]).as_s
      range = item["targetSelectionRange"]? || item["range"]
      "#{uri}:#{position(range["start"])}"
    end
  end

  private def self.edits(result)
    actual = [] of String

    if changes = result["changes"]?
      changes.as_h.each do |uri, edits|
        collect_edits(actual, uri, edits)
      end
    end

    if changes = result["documentChanges"]?
      changes.as_a.each do |change|
        unless change["textDocument"]?
          return ["unexpected resource operation"]
        end

        collect_edits(actual, change["textDocument"]["uri"].as_s, change["edits"])
      end
    end

    if actual.uniq != actual
      return ["duplicate edit"]
    end

    actual
  end

  private def self.collect_edits(actual, uri, changes)
    changes.as_a.each do |edit|
      range = edit["range"]
      start = position(range["start"])
      finish = position(range["end"])
      actual << "#{uri}:#{start}-#{finish}=#{edit["newText"].as_s}"
    end
  end
end
