module FormatServer
  def self.result(message : JSON::Any, mode : String) : JSON::Any
    case message["method"]
    when "initialize"
      capabilities(mode)
    when "textDocument/onTypeFormatting", "textDocument/willSaveWaitUntil"
      if mode == "timed" && message["params"]["position"]?
        params = message["params"]
        line = params["position"]["line"].as_i
        if params["ch"] == "\n"
          line -= 1
        end
        range = {start: {line: line, character: 0}, end: {line: line, character: 14}}
        return JSON.parse([{range: range, newText: "puts(\"💎\", 1 + 2)"}].to_json)
      end

      edits(mode)
    else
      JSON::Any.new(nil)
    end
  end

  private def self.capabilities(mode)
    sync = {openClose: true, change: 2, willSave: mode != "wait-only",
            willSaveWaitUntil: !mode.in?("trigger-only", "disabled")}
    triggers = case mode
               when "disabled"     then {firstTriggerCharacter: ";"}
               when "trigger-only" then {firstTriggerCharacter: "\n"}
               when "wait-only"    then nil
               else                     {firstTriggerCharacter: ")", moreTriggerCharacter: [";", "\n"]}
               end
    JSON.parse({capabilities: {textDocumentSync: sync, documentOnTypeFormattingProvider: triggers}}.to_json)
  end

  private def self.edits(mode)
    case mode
    when "null"
      JSON::Any.new(nil)
    when "empty"
      JSON.parse("[]")
    when "whole"
      range = {start: point(0), end: {line: 4, character: 0}}
      JSON.parse([{range: range, newText: "puts(\"💎\", 1 + 2)\r\n"}].to_json)
    when "wrong"
      JSON.parse([edit(0, 14, "puts(\"💎\", 1 - 2)")].to_json)
    when "overlap"
      JSON.parse([edit(10, 13, " 1 + 2"), edit(11, 12, "+")].to_json)
    when "split"
      JSON.parse([edit(7, 7, " ")].to_json)
    else
      JSON.parse([12, 10, 11].map { |column| edit(column, column, " ") }.to_json)
    end
  end

  private def self.edit(left, right, text)
    {range: {start: point(left), end: point(right)}, newText: text}
  end

  private def self.point(column)
    {line: 0, character: column}
  end
end
