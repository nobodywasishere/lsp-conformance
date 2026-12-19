require "json"
require "uri"

record Check, line : Int32, character : Int32, feature : String, expected : String do
  def self.parse(text : String) : Array(Check)
    checks = [] of Check
    source = ""
    line = -1
    text.lines.each_with_index do |row, i|
      if row.matches?(/^\s*#\s*\^/)
        match = row.match(/^\s*#\s*\^\s*(hover|definition):\s*(\S.*)$/) || raise "Invalid check: #{row}"
        column = row.index!('^')
        raise "Invalid cursor: #{row}" unless source[column]?
        expected = match[2].strip
        raise "Invalid line: #{row}" if match[1] == "definition" && expected.to_i <= 0
        checks << new(line, source[0, column].to_utf16.size, match[1], expected)
      else
        source, line = row, i
      end
    end
    raise "No checks in fixture" if checks.empty?
    checks
  end

  def judge(result : JSON::Any, uri : String) : String
    return "missing" if result.raw.nil?
    return judge_hover(result["contents"]) if feature == "hover"

    locations = result.as_a? || [result]
    return "missing" if locations.empty?
    correct = locations.all? do |location|
      target = (location["targetUri"]? || location["uri"]).as_s
      range = location["targetSelectionRange"]? || location["range"]
      target == uri && range["start"]["line"].as_i + 1 == expected.to_i
    end
    correct ? "pass" : "wrong"
  end

  private def judge_hover(contents : JSON::Any) : String
    text = (contents.as_a? || [contents]).map { |part| part.as_s? || part["value"].as_s }.join("\n")
    return "missing" if text.blank?
    text.matches?(/(?<!\w)#{Regex.escape(expected)}(?!\w)/) ? "pass" : "wrong"
  end
end
