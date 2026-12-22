require "json"

# Answers every question by comparing words. It has no notion of scope,
# overloads or types, so checks it passes say little about a server.
class Words
  # A word's position in UTF-16 units.
  struct Occurrence
    getter uri : String
    getter line : Int32
    getter first : Int32
    getter last : Int32
    getter text : String

    def initialize(@uri : String, @line : Int32, @first : Int32, @last : Int32, @text : String) : Nil
    end

    # An instance variable and its accessor share a name.
    def name : String
      text.lstrip('@')
    end

    def range : Hash(String, Hash(String, Int32))
      {"start" => {"line" => line, "character" => first}, "end" => {"line" => line, "character" => last}}
    end
  end

  WORD        = /@{0,2}[\p{L}_][\p{L}\p{N}_]*[?!]?/
  DECLARATION = /\b(?:def|class|struct|module|macro|alias|enum|lib|annotation|fun|union)\s+(?:self\.)?\z/

  CAPABILITIES = {
    textDocumentSync: 1, hoverProvider: true, definitionProvider: true, referencesProvider: true,
    documentHighlightProvider: true, documentSymbolProvider: true, workspaceSymbolProvider: true,
    selectionRangeProvider: true, renameProvider: {prepareProvider: true},
    completionProvider: {} of String => String,
  }

  @words = {} of String => Array(Occurrence)
  @declarations = {} of String => Array(Occurrence)

  def open(uri : String, text : String) : Nil
    @words[uri] = [] of Occurrence
    @declarations[uri] = [] of Occurrence
    text.each_line.with_index do |line, number|
      # Comments aren't code, but "#{" starts an interpolation.
      scan(uri, line.sub(/(^|\s)#(?!\{).*/, ""), number)
    end
  end

  def answer(method : String, params : JSON::Any) : String
    case method
    when "initialize"
      {capabilities: CAPABILITIES}.to_json
    when "workspace/symbol"
      query = params["query"].as_s
      symbols(@declarations.values.flatten.select(&.text.==(query)))
    when "textDocument/documentSymbol"
      symbols(@declarations[params["textDocument"]["uri"].as_s]? || [] of Occurrence)
    when "textDocument/completion"
      @words.values.flatten.map(&.text).uniq!.sort!.map { |text| {label: text} }.to_json
    else
      word = at(params)
      word ? answer_at(method, word, params) : "null"
    end
  end

  private def answer_at(method, word, params)
    same = @words.values.flatten.select(&.name.==(word.name))
    case method
    when "textDocument/hover"
      {contents: {kind: "markdown", value: "```crystal\n#{word.text} : String\n```"}}.to_json
    when "textDocument/definition"
      declared = @declarations.values.flatten.find(&.text.==(word.text))
      locations([declared || same.first])
    when "textDocument/references"
      locations(same)
    when "textDocument/documentHighlight"
      same.select(&.uri.==(word.uri)).map { |item| {range: item.range} }.to_json
    when "textDocument/selectionRange"
      [{range: word.range}].to_json
    when "textDocument/prepareRename"
      word.range.to_json
    when "textDocument/rename"
      rename(same, params["newName"].as_s)
    else
      "null"
    end
  end

  private def rename(same, name)
    edits = same.group_by(&.uri).transform_values do |items|
      items.map do |item|
        sigil = "@" * (item.text.size - item.name.size)
        {range: item.range, newText: sigil + name.lstrip('@')}
      end
    end
    {changes: edits}.to_json
  end

  private def locations(items)
    items.map { |item| {uri: item.uri, range: item.range} }.to_json
  end

  private def symbols(items)
    items.map do |item|
      {name: item.text, kind: 5, range: item.range, selectionRange: item.range,
       location: {uri: item.uri, range: item.range}}
    end.to_json
  end

  private def at(params)
    # Requests such as shutdown have no parameters.
    unless params.as_h?
      return
    end

    uri = params["textDocument"]?.try(&.["uri"].as_s)
    position = params["position"]? || params["positions"]?.try(&.as_a.first?)
    unless uri && position
      return
    end

    line, column = position["line"].as_i, position["character"].as_i
    here = (@words[uri]? || [] of Occurrence).select { |word| word.line == line && word.first <= column <= word.last }
    here.find { |word| column < word.last } || here.first?
  end

  private def scan(uri, line, number)
    line.scan(WORD) do |match|
      first = match.pre_match.to_utf16.size
      word = Occurrence.new(uri, number, first, first + match[0].to_utf16.size, match[0])
      @words[uri] << word
      if match.pre_match.matches?(DECLARATION)
        @declarations[uri] << word
      end
    end
  end
end
