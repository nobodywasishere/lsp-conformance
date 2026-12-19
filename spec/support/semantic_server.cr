require "json"
require "./format_server"

module SemanticServer
  def self.command(mode : String, log : String) : Array(String)
    binary = Process.executable_path || raise "Missing spec executable"
    ["/usr/bin/env", "CONFORMANCE_TEST_SERVER=#{log}", "SEMANTIC_TEST=#{mode}", binary]
  end

  def self.result(message : JSON::Any) : JSON::Any
    mode = ENV["SEMANTIC_TEST"]
    if mode.starts_with?("format-")
      return FormatServer.result(message, mode.lchop("format-"))
    end

    params = message["params"]
    case message["method"]
    when "initialize"
      initialize_result(mode)
    when "textDocument/inlineCompletion"
      completion(mode, params["position"])
    when "textDocument/inlineValue"
      inline_value(mode, params["context"]["stoppedLocation"])
    when "textDocument/linkedEditingRange"
      linked(mode)
    when "textDocument/moniker"
      moniker(mode, params)
    when "textDocument/completion"
      completions(mode)
    when "completionItem/resolve"
      params.as_h["documentation"] = JSON.parse({kind: "markdown", value: "Returns the **parcel**\ntracking number."}.to_json)
      if mode == "swapped"
        params.as_h["label"] = JSON::Any.new("unrelated")
      end
      params
    when "workspace/symbol"
      symbols(mode, params["query"].as_s)
    when "workspaceSymbol/resolve"
      resolve_symbol(mode, params)
    else
      JSON::Any.new(nil)
    end
  end

  private def self.resolve_symbol(mode, params)
    if mode == "swapped"
      params.as_h["name"] = JSON::Any.new("OtherManifest")
    end

    params["location"].as_h["range"] = span(mode == "wrong" ? 2 : 0, 6, 6 + params["name"].as_s.size)
    params
  end

  private def self.initialize_result(mode)
    resolver = {resolveProvider: !mode.in?("disabled", "eager")}
    enabled = mode != "disabled"
    caps = {completionProvider: resolver, workspaceSymbolProvider: resolver,
            linkedEditingRangeProvider: enabled, monikerProvider: enabled,
            inlineCompletionProvider: enabled && mode != "values" ? JSON.parse("{}") : nil,
            inlineValueProvider: enabled && mode != "suggestions"}
    JSON.parse({capabilities: caps}.to_json)
  end

  private def self.completion(mode, point)
    line = point["line"].as_i
    prefix, suffix = line == 2 ? {"fee", "_total"} : {"unit", "_price"}
    right = point["character"].as_i
    range = span(line, right - prefix.size, right)
    case mode
    when "snippet"
      insert = {kind: "snippet", value: prefix + "${1:#{suffix}}$0"}
      JSON.parse({items: [{insertText: "other"}, {range: range, insertText: insert}]}.to_json)
    when "wrong"
      JSON.parse([{insertText: suffix, range: range}].to_json)
    when "filter"
      JSON.parse([{insertText: prefix + suffix, range: range, filterText: "hidden"}].to_json)
    when "empty"
      JSON.parse(%({"items":[]}))
    else
      JSON.parse([{insertText: suffix, command: {title: "Ignore", command: "test.ignore"}}].to_json)
    end
  end

  private def self.inline_value(mode, range)
    name, value = range["start"]["line"] == 4 ? {"fee_total", 42} : {"unit_price", 12}
    case mode
    when "snippet" then JSON.parse([{range: range, text: "#{name}: #{value}"}].to_json)
    when "lookup"  then JSON.parse([{range: range, caseSensitiveLookup: true}].to_json)
    when "expr"    then JSON.parse([{range: range, expression: "(#{name})"}].to_json)
    when "wrong"   then JSON.parse([{range: range, text: "#{name} = #{value + 1}"}].to_json)
    when "filter"  then JSON.parse([{range: range, variableName: "wrong", caseSensitiveLookup: true}].to_json)
    when "empty"   then JSON::Any.new(nil)
    else                JSON.parse([{range: range}].to_json)
    end
  end

  private def self.linked(mode)
    ranges = [span(4, 2, 6), span(0, 13, 17)]
    case mode
    when "extra"
      ranges << span(10, 2, 6)
    when "wrong"
      ranges[0] = span(3, 11, 15)
    when "duplicate"
      ranges[0] = ranges[1]
    end

    JSON.parse({ranges: ranges, wordPattern: "[A-Z]+"}.to_json)
  end

  private def self.moniker(mode, params)
    line = params["position"]["line"].as_i
    call = line.in?(14, 17)
    scheme = mode == "disjoint" && call ? "other" : "mock"
    id = line.in?(1, 14) || mode == "collision" ? "opaque:42" : "id/9"
    if mode == "swapped" && call
      id = "unknown"
    end

    kind = call ? "import" : "export"
    scope = mode == "project" ? "project" : "document"
    if mode.in?("project", "local")
      id = "garden"
    end

    JSON.parse([{scheme: scheme, identifier: id, unique: scope, kind: kind}].to_json)
  end

  private def self.span(line, left, right)
    JSON.parse({start: {line: line, character: left}, end: {line: line, character: right}}.to_json)
  end

  private def self.completions(mode)
    item = {label: "tracking_number()", kind: 2, sortText: "001"}
    if mode == "eager"
      return JSON.parse([item.merge(documentation: "Returns the parcel tracking number.")].to_json)
    end

    defaults = {data: {opaque: [1, nil, "💎"]}}
    items = [{label: "other"}, item]
    JSON.parse({isIncomplete: false, items: items, itemDefaults: defaults}.to_json)
  end

  private def self.symbols(mode, query)
    location = {uri: query == "GardenGate" ? "file:///gate.cr" : "file://localhost/search_items.cr"}
    item = {name: query, kind: 5, location: location, data: {nested: [false, 0, "id"]}}
    if mode == "eager"
      return JSON.parse([item.merge(location: location.merge(range: span(0, 0, 22)))].to_json)
    end

    JSON.parse([item.merge(name: "Other"), item].to_json)
  end
end
