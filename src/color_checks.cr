require "./text_edits"

module ColorChecks
  class NoRange < Exception
  end

  CHANNELS = %w[red green blue alpha]
  HEX      = /\A#(?:[a-f0-9]{3,4}|[a-f0-9]{6}|[a-f0-9]{8})\z/i

  def self.request(client : Client, doc : Document, check : Check, limit : Time::Span) : JSON::Any
    deadline = Time.instant + limit
    document = {uri: doc.uri}
    colors = client.request("textDocument/documentColor", {textDocument: document}, limit)
    literal = source_literal(doc, check)
    found = colors.as_a?.try(&.find { |item| covers?(item["range"], check, literal) })
    unless found
      raise NoRange.new("No corresponding color range")
    end

    remaining = deadline - Time.instant
    if remaining <= Time::Span.zero
      raise Client::RequestTimeout.new("No time left for color presentation")
    end

    span = found["range"]
    red, green, blue, alpha = hex(check.expected)
    color = {red: red, green: green, blue: blue, alpha: alpha}
    params = {textDocument: document, range: span, color: color}
    result = client.request("textDocument/colorPresentation", params, remaining)
    with_default_edits(result, span)
  rescue KeyError | TypeCastError | OverflowError
    raise Client::ResponseError.new("Malformed color information")
  end

  # A presentation with only a label replaces the request range. Keep
  # that range even if the provider included the surrounding quotes.
  private def self.with_default_edits(result, span)
    result.as_a?.try &.each do |item|
      unless item["textEdit"]?.try(&.raw)
        item.as_h["textEdit"] = JSON::Any.new({"range" => span, "newText" => item["label"]})
      end
    end
    result
  end

  def self.judge(check : Check, result : JSON::Any, doc : Document) : String
    if result.as_a.empty?
      return "missing"
    end

    literal = source_literal(doc, check)
    wanted = hex(check.expected)
    matched = result.as_a.any? do |item|
      if check.feature == "documentColor"
        covers?(item["range"], check, literal) && matches?(components(item["color"]), wanted)
      else
        presentation?(item, check, doc, literal, wanted)
      end
    end

    matched ? "pass" : "wrong"
  end

  private def self.source_literal(doc, check)
    line = doc.current_text.lines[check.line]
    line.scan(/#[a-f0-9]+/i) do |literal|
      if literal.pre_match.to_utf16.size == check.character
        return literal
      end
    end

    raise ArgumentError.new("Expected color at #{doc.path}:#{check.line + 1}")
  end

  private def self.range(check, width)
    {start: {line: check.line, character: check.character},
     end:   {line: check.line, character: check.character + width}}
  end

  private def self.covers?(span, check, literal)
    start = span["start"]
    finish = span["end"]
    unless start["line"] == check.line && finish["line"] == check.line
      return false
    end

    left = check.character
    right = left + literal[0].size
    actual = {start["character"].as_i, finish["character"].as_i}
    quoted = literal.pre_match.ends_with?('"') && literal.post_match.starts_with?('"')
    actual == {left, right} || (quoted && actual == {left - 1, right + 1})
  end

  private def self.components(color)
    CHANNELS.map do |channel|
      raw = color[channel].raw
      unless raw.is_a?(Number)
        return
      end
      raw.to_f
    end
  end

  private def self.hex(text)
    digits = text.lchop('#')
    if digits.size <= 4
      digits = digits.chars.join { |digit| "#{digit}#{digit}" }
    end
    if digits.size == 6
      digits += "ff"
    end

    [0, 2, 4, 6].map { |offset| digits[offset, 2].to_i(16) / 255.0 }
  end

  private def self.matches?(actual, wanted)
    unless actual && actual.size == 4
      return false
    end

    actual.each_with_index.all? do |channel, index|
      channel.in?(0.0..1.0) && (channel - wanted[index]).abs <= 0.5 / 255
    end
  end

  private def self.presentation?(item, check, doc, literal, wanted)
    label = item["label"].as_s
    edit = item["textEdit"]? || JSON.parse({range: range(check, literal[0].size), newText: label}.to_json)
    edits = [edit]
    if extra = item["additionalTextEdits"]?
      edits.concat(extra.as_a)
    end

    text = doc.current_text
    changed = TextEdits.apply(text, edits) || return false
    lines = text.lines(chomp: false)
    left = lines.first(check.line).sum(&.bytesize) + literal.pre_match.bytesize
    right = left + literal[0].bytesize
    prefix = text.byte_slice(0, left)
    suffix = text.byte_slice(right)
    unless changed.starts_with?(prefix) && changed.ends_with?(suffix) && changed.bytesize > prefix.bytesize + suffix.bytesize
      return false
    end

    value = changed.byte_slice(left, changed.bytesize - left - suffix.bytesize)
    matches?(parse(value), wanted)
  end

  private def self.parse(value)
    if value.matches?(HEX)
      return hex(value)
    end

    function = value.match(/\Argba?\(([^()]*)\)\z/i) || return
    parts = function[1].strip.split(/\s*,\s*|\s*\/\s*|\s+/)
    unless parts.size.in?(3, 4)
      return
    end

    values = parts.map_with_index do |part, index|
      number = part.rchop('%').to_f? || return
      divisor = part.ends_with?('%') ? 100 : (index == 3 ? 1 : 255)
      number / divisor
    end

    if values.size == 3
      values << 1.0
    end
    values
  end
end
