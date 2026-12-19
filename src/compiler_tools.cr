require "./benchmark"

# Each invocation sees only the runner's disposable, marker-free workspace.
class CompilerTools
  def initialize(@command : Array(String), @root : String, @log : IO? = nil,
                 @timeout : Time::Span = 10.seconds) : Nil
  end

  def self.path(doc : Document) : String
    URI.decode(URI.parse(doc.uri).path)
  end

  # LSP characters are UTF-16 units. Crystal columns count Unicode scalars.
  def self.column(line : String, character : Int32) : Int32
    units = 0
    line.each_char_with_index do |char, index|
      if units == character
        return index + 1
      end
      units += char.ord > 0xffff ? 2 : 1
    end

    if units == character
      return line.size + 1
    end
    raise ArgumentError.new("Invalid UTF-16 cursor")
  end

  def query(doc : Document, check : Check, docs : Array(Document)) : JSON::Any
    path = CompilerTools.path(doc)
    case check.feature
    when "diagnostic"
      return diagnostics(path)
    when "formatting"
      return formatting(doc)
    end

    line = doc.current_text.lines[check.line]
    column = CompilerTools.column(line, check.character)
    cursor = "#{path}:#{check.line + 1}:#{column}"
    name = line[column - 1..][/\A@{0,2}[\p{L}_][\p{L}\p{N}_]*[?!]?/]?
    case check.feature
    when "hover"
      data = tool("context", path, "-c", cursor)
      # Calls are keyed by their full expression, not just their method
      # name. A local of the same name must not answer a receiver query.
      if name && (receiver = line[0, column - 1].match(/(?:[\p{L}_@][\p{L}\p{N}_@]*\.)+\z/))
        name = receiver[0] + name
      end
      context(data, name)
    when "definition", "declaration"
      data = tool("implementations", path, "-c", cursor)
      implementations(data, docs)
    when "supertypes", "subtypes", "prepareTypeHierarchy"
      unless name
        return JSON::Any.new(nil)
      end
      tree = tool("hierarchy", path, "-e", "^#{Regex.escape(name)}$")
      relatives = hierarchy(tree, name, check.feature) || [] of String
      JSON.parse(relatives.map { |relative| {name: relative} }.to_json)
    else
      raise "Unsupported compiler query: #{check.assertion}"
    end
  end

  private def tool(name, path, flag, argument)
    success, output, errors = run(["tool", name, "-f", "json", flag, argument, path])
    unless success
      # Semantic tools cannot answer a query when the program fails to typecheck.
      if errors.lstrip.starts_with?('[') && JSON.parse(errors).as_a?.try(&.present?)
        raise Unavailable.new("Source rejected by crystal tool #{name}")
      end
      raise "crystal tool #{name} failed: #{errors[0, 300]}"
    end

    JSON.parse(output)
  end

  class Unavailable < Exception
  end

  private def context(data, name)
    if data["status"] == "failed" || !name
      return JSON::Any.new(nil)
    end

    types = data["contexts"].as_a.map { |scope| scope[name]?.try(&.as_s) }.uniq!
    if types.size > 1
      raise Unavailable.new("Multiple compiler contexts disagree on #{name}")
    end

    type = types.first? || return JSON::Any.new(nil)
    JSON.parse({contents: type}.to_json)
  end

  private def implementations(data, docs)
    if data["status"] == "failed"
      return JSON::Any.new(nil)
    end

    locations = data["implementations"].as_a.map do |target|
      uri = Client.file_uri(File.expand_path(target["filename"].as_s, @root))
      line = target["line"].as_i - 1
      start = target["column"].as_i - 1
      if doc = docs.find { |file| file.uri == uri }
        source = doc.current_text.lines[line]
        # The compiler reports the beginning of the declaration, often
        # the def keyword. Locate its name without consulting fixture labels.
        prefix = source[start..].match(/\A(?:(?:private|protected|abstract)\s+)*(?:def|macro|fun|class|struct|module|enum|lib|alias|annotation|type)\s+(?:self\.)?/)
        start = source[0, start].to_utf16.size + (prefix.try(&.[0].to_utf16.size) || 0)
      end
      point = {line: line, character: start}
      {uri: uri, range: {start: point, end: point}}
    end
    JSON.parse(locations.to_json)
  end

  private def hierarchy(node, name, feature, parent = nil) : Array(String)?
    current = EditorResults.display_name(node["name"].as_s)
    children = node["sub_types"].as_a
    if current == name
      case feature
      when "prepareTypeHierarchy" then return [current]
      when "supertypes"           then return parent ? [parent] : [] of String
      else                             return children.map { |child| EditorResults.display_name(child["name"].as_s) }
      end
    end

    children.each do |child|
      if found = hierarchy(child, name, feature, current)
        return found
      end
    end
    nil
  end

  private def diagnostics(path)
    success, _, errors = run(["build", "--no-codegen", "--no-color", "--format", "json", path])
    items = [] of NamedTuple(range: NamedTuple(start: NamedTuple(line: Int32)), severity: Int32)
    if success
      # Warnings are printed as text even with --format json.
      errors.scan(/(?:\A|\n)In ([^\n]+):(\d+):\d+\n/) do |match|
        if File.expand_path(match[1], @root) == path
          items << {range: {start: {line: match[2].to_i - 1}}, severity: 2}
        end
      end
    else
      JSON.parse(errors).as_a.each do |error|
        if File.expand_path(error["file"].as_s, @root) == path && (line = error["line"].as_i?)
          items << {range: {start: {line: line - 1}}, severity: 1}
        end
      end
      if items.empty?
        raise Unavailable.new("Compiler errors outside the queried file")
      end
    end

    JSON.parse({kind: "full", items: items}.to_json)
  end

  private def formatting(doc)
    text = doc.current_text
    success, output, errors = run(["tool", "format", "-"], text)
    unless success
      raise "crystal tool format failed: #{errors[0, 300]}"
    end

    finish = {line: text.count('\n'), character: text.rpartition('\n').last.to_utf16.size}
    range = {start: {line: 0, character: 0}, end: finish}
    JSON.parse([{range: range, newText: output}].to_json)
  end

  private def run(args, input = nil)
    output = IO::Memory.new
    errors = IO::Memory.new
    process = Process.new(@command.first, @command.skip(1) + args, chdir: @root,
      input: input ? IO::Memory.new(input) : Process::Redirect::Close, output: output, error: errors)
    done = Channel(Process::Status | Exception).new(1)
    spawn do
      done.send(process.wait)
    rescue ex
      done.send(ex)
    end

    select
    when status = done.receive
      if status.is_a?(Exception)
        raise status
      end
      @log.try(&.print(errors.to_s))
      {status.success?, output.to_s, errors.to_s}
    when timeout(@timeout)
      begin
        process.signal(Signal::KILL)
      rescue RuntimeError
        # The child exited between the timeout and the signal.
      end
      done.receive
      raise Client::RequestTimeout.new("Timeout: crystal #{args.first(2).join(" ")}")
    end
  end
end
