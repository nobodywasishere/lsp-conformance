require "json"

# Apply simultaneous LSP edits against the original buffer. Positions are
# UTF-16 code units; the byte spans below never split a scalar or CRLF.
module TextEdits
  def self.quick_fix(check : Check, result : JSON::Any, doc : Document) : String
    status = "missing"
    result.as_a.each do |action|
      if action["disabled"]?
        next
      end

      if workspace = action["edit"]?
        groups = collect(workspace, [doc])
        if groups && groups.keys == [doc.uri] && matches_line?(doc, check, groups[doc.uri])
          return "pass"
        end

        status = "wrong"
      elsif action["command"]? && status == "missing"
        status = "unobserved"
      end
    end
    status
  end

  def self.formatting(check : Check, result : JSON::Any, doc : Document) : String
    if result.as_a.empty?
      return "missing"
    end

    matches_line?(doc, check, result.as_a) ? "pass" : "wrong"
  end

  def self.save(check : Check, result : JSON::Any, doc : Document) : String
    if result.raw.nil? || result.as_a.empty?
      return check.operator == "unchanged" ? "pass" : "unobserved"
    end

    matches_line?(doc, check, result.as_a) ? "pass" : "wrong"
  end

  private def self.matches_line?(doc, check, edits)
    text = doc.current_text
    actual = apply(text, edits) || return false
    expected = text.lines
    expected[check.line] = check.feature == "onTypeFormatting" ? check.item_expectation : check.expected

    # Marker lines are blank. A formatter can trim trailing blank lines,
    # normalize line endings or add a final newline.
    normalized(actual.lines, doc.offset) == normalized(expected, doc.offset)
  end

  private def self.normalized(lines, offset)
    if offset == 1 && lines.first?.try(&.empty?)
      lines.shift
    end

    while lines.last?.try(&.blank?)
      lines.pop
    end

    lines
  end

  def self.apply(text : String, edits : Array(JSON::Any), *, clamp : Bool = false) : String?
    lines = text.lines(chomp: false)
    if text.empty? || text.ends_with?('\n')
      lines << ""
    end
    starts = [0]

    lines.each do |line|
      starts << starts.last + line.bytesize
    end

    spans = edits.map_with_index do |edit, index|
      range = edit["range"]
      left = offset(range["start"], lines, starts, clamp)
      right = offset(range["end"], lines, starts, clamp)
      unless left && right && left <= right
        return
      end

      {left, right, index, edit["newText"].as_s}
    end

    cursor = 0
    output = IO::Memory.new

    spans.sort!.each do |left, right, _, replacement|
      if left < cursor
        return
      end

      output << text.byte_slice(cursor, left - cursor) << replacement
      cursor = right
    end

    output << text.byte_slice(cursor)
    output.to_s
  end

  private def self.offset(point, lines, starts, clamp)
    line = point["line"].as_i
    column = point["character"].as_i
    unless line.in?(0...lines.size) && column >= 0
      return
    end

    bytes = starts[line]
    lines[line].chomp.each_char do |char|
      if column.zero?
        return bytes
      end

      column -= char.ord > 0xffff ? 2 : 1
      bytes += char.bytesize
    end

    column.zero? || (clamp && column > 0) ? bytes : nil
  end

  def self.rename(check : Check, result : JSON::Any, documents : Array(Document)) : String
    changes = collect(result, documents)
    unless changes
      return "wrong"
    end

    if changes.empty?
      return "missing"
    end

    actual = {} of String => String
    changes.each do |uri, edits|
      doc = documents.find { |item| item.uri == uri }
      unless doc && edits.uniq.size == edits.size && (text = apply(doc.current_text, edits))
        return "wrong"
      end

      actual[uri] = text
    end

    check.rename_options.any? { |option| expected(documents, option) == actual } ? "pass" : "wrong"
  end

  # Only apply a verified single-document rename to an in-memory snapshot.
  def self.renamed_text(result : JSON::Any, doc : Document) : String?
    groups = collect(result, [doc])
    if groups && groups.keys == [doc.uri]
      apply(doc.current_text, groups[doc.uri])
    end
  end

  private def self.collect(result, documents)
    groups = {} of String => Array(JSON::Any)

    if changes = result["documentChanges"]?
      changes.as_a.each do |entry|
        document = entry["textDocument"]? || return
        uri = document["uri"].as_s
        if groups.has_key?(uri)
          return
        end

        version = document["version"]?
        if version && !version.raw.nil?
          target = documents.find { |doc| doc.uri == uri }
          unless target && version.as_i? == target.version
            return
          end
        end

        groups[uri] = entry["edits"].as_a
      end
    elsif changes = result["changes"]?
      changes.as_h.each do |uri, entries|
        groups[uri] = entries.as_a
      end
    end

    groups.reject { |_, edits| edits.empty? }
  end

  private def self.expected(documents, option)
    texts = {} of String => String
    documents.each do |doc|
      edits = option.compact_map do |name, replacement|
        if label = doc.labels[name]?
          line = label.line + doc.offset
          start = {line: line, character: label.column}
          finish = {line: line, character: label.column + label.width}
          JSON.parse({range: {start: start, end: finish}, newText: replacement}.to_json)
        end
      end

      unless edits.empty?
        texts[doc.uri] = apply(doc.current_text, edits) || raise "Invalid rename expectation"
      end
    end

    texts
  end
end
