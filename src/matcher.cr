require "./check"
require "./editor_results"
require "./text_edits"
require "./document_items"
require "./color_checks"
require "./monikers"
require "./inline_checks"
require "./hover_text"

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
      return DocumentItems.judge(check, result, documents, current)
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
      basic_result(check, result, documents, current)
    end
  end

  # Methods of TCPSocket and OpenSSL contexts. No fixture has such a
  # receiver, so only an unfiltered list of known names contains them.
  UNRELATED = %w[tcp_nodelay? add_x509_verify_flags]

  private def self.basic_result(check, result, documents, current)
    case check.feature
    when "hover"
      hover(check, result["contents"])
    when "completion"
      items = result.as_a? || result["items"].as_a
      labels = items.map { |item| EditorResults.completion_name(item["label"].as_s) }
      unless (labels & UNRELATED).empty?
        return "wrong"
      end

      if check.operator == "visible"
        return visibility(check, labels, items, result)
      end
      check.match_set(labels, check.names)
    when "rename"
      TextEdits.rename(check, result, documents)
    else
      actual = locations(result, documents, check.feature)
      if check.assertion == "implementation"
        return implementations(check, actual, documents, current)
      end

      wanted = check.location_check? ? targets(documents, check.names) : [] of String
      check.match_set(actual, wanted)
    end
  end

  # The queried declaration may lead its own list of implementations.
  private def self.implementations(check, actual, documents, current)
    options = check.location_options.map { |names| targets(documents, names) }
    if current
      actual -= ["#{current.uri}:#{check.line}:#{check.character}"] - options.flatten
    end

    if actual.empty?
      return "missing"
    end

    options.any? { |wanted| actual.to_set == wanted.to_set } ? "pass" : "wrong"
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

    if check.operator == "type"
      return hover_type(HoverText.new(text), check.expected)
    end

    matches_hover?(check, text) ? "pass" : "wrong"
  end

  private def self.matches_hover?(check, text)
    expected = check.expected

    case check.operator
    when "equals"            then text == expected
    when "excludes"          then !text.includes?(expected)
    when "includes", "hover" then text.includes?(expected)
    when "signature"         then HoverText.new(text).matches_signature?(expected)
    else                          HoverText.new(text).documentation.includes?(expected)
    end
  end

  # Leaving out a type or part of one tells the reader less than another
  # type would. Only call the answer wrong if it contradicts the compiler.
  private def self.hover_type(hover, expected)
    unless text = hover.type
      return "missing"
    end

    actual = TypeName.parse(text)
    wanted = TypeName.parse(expected) || raise "Invalid type #{expected}"
    if actual.nil?
      "wrong"
    elsif actual == wanted
      "pass"
    elsif actual.placeholder?
      "missing"
    else
      actual.outline_of?(wanted) ? "partial" : "wrong"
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
