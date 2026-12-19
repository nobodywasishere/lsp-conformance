require "./check"

module Matcher
  def self.judge(check : Check, result : JSON::Any, documents : Array(Document)) : String
    if result.raw.nil?
      return check.operator == "empty" ? "pass" : "missing"
    end

    case check.feature
    when "hover"
      hover(check, result["contents"])
    when "completion"
      items = result.as_a? || result["items"].as_a
      check.match_set(items.map(&.["label"].as_s), check.names)
    else
      actual = check.feature == "rename" ? edits(result) : locations(result)
      wanted = check.location_check? ? targets(documents, check) : [] of String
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
    signature, docs = hover_sections(text)
    expected = check.expected

    case check.operator
    when "type"                  then hover_type(signature) == expected
    when "signature"             then signature == expected
    when "documentation", "docs" then docs.includes?(expected)
    when "equals"                then text == expected
    when "excludes"              then !text.includes?(expected)
    else                              text.includes?(expected)
    end
  end

  private def self.hover_sections(text)
    if fence = text.match(/\A```[^\n]*\n([\s\S]*?)\n```/)
      {fence[1].strip, text[fence.end..].strip}
    else
      signature, _, docs = text.partition('\n')
      {signature.strip, docs.strip}
    end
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

    if line.matches?(/\A(?:[A-Z]|::|\{)/)
      line
    end
  end

  private def self.targets(documents, check)
    check.names.map do |name|
      doc = documents.find(&.labels.has_key?(name)) || raise "Unresolved label #{name}"
      label = doc.labels[name]
      line = label.line + doc.offset
      position = "#{doc.uri}:#{line}:#{label.column}"

      if check.feature == "rename"
        position += "-#{line}:#{label.column + label.width}=#{check.replacement_for(name)}"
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
