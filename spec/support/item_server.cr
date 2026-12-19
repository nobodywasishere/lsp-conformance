require "json"

module ItemServer
  @@green = false
  @@orange = false

  def self.change(text : String) : Nil
    @@green = text.includes?("green")
    @@orange = text.includes?("f80")
  end

  def self.command(log : String? = nil) : Array(String)
    binary = Process.executable_path || raise "Missing spec executable"
    ["/usr/bin/env", "CONFORMANCE_TEST_SERVER=#{log}", "ITEM_TEST=1", binary]
  end

  def self.handles?(method : String) : Bool
    ENV.has_key?("ITEM_TEST") && method.in?("textDocument/documentLink", "documentLink/resolve",
      "textDocument/codeLens", "codeLens/resolve", "textDocument/documentColor", "textDocument/colorPresentation",
      "textDocument/inlayHint", "inlayHint/resolve")
  end

  def self.result(message : JSON::Any) : JSON::Any
    params = message["params"]
    case message["method"]
    when "textDocument/inlayHint"
      JSON.parse([{position: {line: 0, character: 5}, label: ": Int32", data: {item: 5}}].to_json)
    when "inlayHint/resolve"
      position = params["data"]["item"].as_i
      label = [{value: ": "}, {value: "Int32"}]
      JSON.parse({position: {line: 0, character: position}, label: label, tooltip: "Type"}.to_json)
    when "textDocument/documentColor"
      JSON.parse([
        {range: span(4, 31, 35), color: @@orange ? {red: 1, green: 0.533, blue: 0, alpha: 1} : {red: 0.667, green: 0.733, blue: 0.8, alpha: 1}},
        {range: span(0, 10, 19), color: {red: 1, green: 0, blue: 0, alpha: 1}},
        {range: span(4, 18, 27), color: {red: 0.094, green: 0.627, blue: 0.984, alpha: 0.502}},
      ].to_json)
    when "textDocument/colorPresentation"
      if params["color"]["green"] == 1.0
        JSON.parse([{label: "\"#0F0\""}].to_json)
      else
        edit = {range: params["range"], newText: "rgba(255, 0, 0, 0.502)"}
        JSON.parse([{label: "RGBA", textEdit: edit}].to_json)
      end
    when "textDocument/documentLink"
      lazy = {range: span(0, 9, @@green ? 20 : 18), data: {token: "opaque", index: 42}}
      eager = {range: span(4, 8, 26), target: "file://localhost/lib/blue%20shade.cr#L1"}
      JSON.parse([eager, lazy].to_json)
    when "documentLink/resolve"
      params["data"]["index"].as_i.should eq(42)
      params.as_h["target"] = JSON::Any.new(@@green ? "file:///lib/green.cr" : "file:///lib/red.cr")
      params
    when "textDocument/codeLens"
      first = {range: span(2, 0, 0), command: {title: "Exécuter", command: "tests.run"}}
      second = {range: span(4, 2, 4), data: [3, 7]}
      JSON.parse([first, second].to_json)
    else
      params["data"][1].as_i.should eq(7)
      params.as_h["command"] = JSON.parse({title: "▶", command: "other.id", arguments: [1]}.to_json)
      params
    end
  end

  private def self.span(line, left, right)
    {start: {line: line, character: left}, end: {line: line, character: right}}
  end
end
