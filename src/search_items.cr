require "json"

module SearchItems
  def self.unpack(result : JSON::Any, check : Check) : JSON::Any
    check.feature == "completion" ? completion_items(result) : result
  end

  # The client advertises only data as an inherited completion default.
  # An explicit item value takes precedence, even if it is JSON null.
  def self.completion_items(result : JSON::Any) : JSON::Any
    unless result.as_h?
      return result
    end

    items = result["items"]
    defaults = result["itemDefaults"]?.try(&.as_h?)
    data = defaults.try(&.["data"]?) || return items
    JSON::Any.new(items.as_a.map do |item|
      if item.as_h.has_key?("data")
        item
      else
        JSON::Any.new(item.as_h.merge({"data" => data}))
      end
    end)
  end

  def self.pending?(item : JSON::Any, check : Check) : Bool
    unless named?(item, check)
      return false
    end

    if check.feature == "completion"
      return documentation(item).blank?
    end

    !item["location"]["range"]?.try(&.raw)
  end

  def self.same_item?(check : Check, item : JSON::Any, reply : JSON::Any) : Bool
    if check.feature == "completion"
      return %w[label kind insertText filterText sortText textEdit].all? { |field| item[field]? == reply[field]? }
    end

    item["name"] == reply["name"]? && item["kind"] == reply["kind"]? &&
      DocumentItems.same_file?(reply["location"]["uri"].as_s, item["location"]["uri"].as_s)
  end

  def self.judge(check : Check, result : JSON::Any, documents : Array(Document)) : String
    items = unpack(result, check).as_a
    if items.empty?
      return "missing"
    end

    missing_detail = false
    matched = items.any? do |item|
      unless item.as_h? && named?(item, check)
        next false
      end

      if pending?(item, check)
        missing_detail = true
        next false
      end

      if check.feature == "completion"
        normalize(documentation(item)).includes?(normalize(check.item_expectation))
      else
        location?(item["location"], documents, check.item_expectation)
      end
    end

    if matched
      return "pass"
    end

    missing_detail ? "unobserved" : "wrong"
  end

  private def self.named?(item, check)
    if check.feature == "completion"
      return EditorResults.completion_name(item["label"].as_s) == check.item_name
    end

    EditorResults.display_name(item["name"].as_s.lchop("::")) == check.item_name
  end

  private def self.documentation(item)
    docs = item["documentation"]? || return ""
    docs.as_s? || docs.as_h?.try(&.["value"]?).try(&.as_s?) || ""
  end

  private def self.normalize(text)
    text.gsub(/`|\*\*/, "").split.join(" ")
  end

  private def self.location?(location, documents, name)
    doc = documents.find(&.labels.has_key?(name)) || return false
    unless DocumentItems.same_file?(location["uri"].as_s, doc.uri)
      return false
    end

    range = location["range"]? || return false
    label = doc.labels[name]
    line = label.line + doc.offset
    start = range["start"]
    finish = range["end"]
    start["line"] == line && start["character"].as_i.in?(0..label.column) &&
      {finish["line"].as_i, finish["character"].as_i} >= {line, label.column + label.width}
  end
end
