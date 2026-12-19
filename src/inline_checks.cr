require "./text_edits"

module InlineChecks
  def self.judge(check : Check, result : JSON::Any, doc : Document) : String
    completion = check.feature == "inlineCompletion"
    items = completion && result.as_h? ? result["items"].as_a : result.as_a
    if items.empty?
      return "missing"
    end

    line = doc.current_text.lines[check.line]
    statuses = items.map do |item|
      if completion
        suggestion(check, item, line)
      else
        value?(check, item) ? "pass" : "wrong"
      end
    rescue KeyError | TypeCastError | OverflowError
      "wrong"
    end

    if statuses.includes?("pass")
      return "pass"
    end

    statuses.includes?("unobserved") ? "unobserved" : "wrong"
  end

  private def self.suggestion(check, item, line)
    insertion = item["insertText"]
    text = insertion.as_s? || snippet(insertion) || return "unobserved"
    filter = item["filterText"]?.try(&.as_s.presence) || text
    expected = line[0, line.size - line.lstrip.size] + check.expected
    matched = starts(check, item, line).any? do |left|
      # Apply just the single-line replacement. Never execute its command.
      range = {start: {line: 0, character: left}, end: {line: 0, character: check.character}}
      edit = JSON.parse({range: range, newText: ""}.to_json)
      prefix = TextEdits.apply(line, [edit])
      prefix && filter.starts_with?(line.lchop(prefix)) && prefix + text == expected
    end
    matched ? "pass" : "wrong"
  end

  private def self.starts(check, item, line)
    if range = item["range"]?
      start = range["start"]
      finish = range["end"]
      if start["line"] == check.line && finish["line"] == check.line && finish["character"] == check.character
        return [start["character"].as_i]
      end

      return [] of Int32
    end

    # Clients can insert at the caret or replace the current word.
    [check.character, line.sub(/[\p{L}\p{N}_]+\z/, "").to_utf16.size]
  end

  private def self.snippet(insertion)
    unless insertion["kind"] == "snippet"
      raise TypeCastError.new("Invalid inline insertion")
    end

    # Compare the initial preview. Runtime variables and transformations
    # need editor state, so leave those suggestions unobserved.
    text = insertion["value"].as_s
    defaults = {} of String => String
    text.scan(/\$\{(\d+):([^${}\\]*)\}/) do |match|
      defaults[match[1]] = match[2]
    end

    preview = text.gsub(/\$(?:(\d+)|\{(\d+)(?::[^${}\\]*)?\})/) do |_, match|
      defaults.fetch(match[1]? || match[2], "")
    end
    unless preview.includes?('$') || preview.includes?('\\')
      preview
    end
  end

  private def self.value?(check, item)
    range = item["range"]
    start = range["start"]
    finish = range["end"]
    name = check.item_name
    unless start["line"] == check.line && finish["line"] == check.line &&
           start["character"] == check.character && finish["character"] == check.character + name.to_utf16.size
      return false
    end

    if text = item["text"]?
      return text.as_s.strip.matches?(/\A(?:#{Regex.escape(name)}\s*(?:=|:)\s*)?#{Regex.escape(check.item_expectation)}\z/)
    end

    if item["caseSensitiveLookup"]? || item["variableName"]?
      sensitive = item["caseSensitiveLookup"].as_bool
      variable = item["variableName"]?.try(&.as_s) || name
      return sensitive ? variable == name : variable.downcase == name.downcase
    end

    expression = item["expression"]?.try(&.as_s.strip) || name
    expression == name || expression == "(#{name})"
  end
end
