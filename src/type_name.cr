require "compiler/crystal/syntax"

# A type written in any of Crystal's equivalent spellings. Parsing with
# the compiler avoids treating one server's notation as the right one.
class TypeName
  PLACEHOLDER = "_"
  UNION       = "|"
  ALIASES     = {"Bytes" => "Slice(UInt8)"}

  getter name : String
  getter arguments : Array(TypeName)

  def initialize(@name : String, @arguments : Array(TypeName) = [] of TypeName) : Nil
  end

  # Return nothing unless the whole text is a type. An assigned value or
  # comment may follow it. A virtual type's plus sign carries no meaning
  # for the reader, and a lone question mark stands for an unknown part.
  def self.parse(text : String) : TypeName?
    source = text.gsub(/(?<=[\w)])\+/, "").gsub(/(?<![\w)\]}*?])\?/, PLACEHOLDER)
    parser = Crystal::Parser.new(source)
    parser.next_token_skip_space
    node = parser.parse_bare_proc_type
    parser.skip_space

    unless parser.token.type.eof? || parser.token.type.op_eq?
      return
    end

    from(node)
  rescue Crystal::SyntaxException
    nil
  end

  private def self.from(node : Crystal::ASTNode) : TypeName?
    case node
    when Crystal::Path          then path(node)
    when Crystal::Underscore    then new(PLACEHOLDER)
    when Crystal::NumberLiteral then new(node.value)
    when Crystal::Union         then union(node.types)
    when Crystal::Generic       then generic(node)
    when Crystal::ProcNotation  then proc_type(node)
    when Crystal::Metaclass     then combine(".class", [node.name] of Crystal::ASTNode)
    end
  end

  private def self.path(node)
    name = node.names.join("::")

    # A lone letter is a type parameter that was never substituted.
    if name.matches?(/\A[A-Z]\d?\z/)
      return new(PLACEHOLDER)
    end

    (full = ALIASES[name]?) ? parse(full) : new(name)
  end

  private def self.combine(name, nodes)
    parts = nodes.map { |node| from(node) || return }
    new(name, parts)
  end

  private def self.union(nodes)
    parts = combine(UNION, nodes).try(&.arguments) || return
    members = parts.flat_map { |part| part.name == UNION ? part.arguments : [part] }
    members = members.uniq(&.to_s).sort_by!(&.to_s)
    members.size == 1 ? members.first : new(UNION, members)
  end

  private def self.generic(node)
    name = node.name.as?(Crystal::Path).try(&.names.join("::")) || return

    if name == "Union"
      return union(node.type_vars)
    end

    if fields = node.named_args
      parts = fields.map do |field|
        type = from(field.value) || return
        new("#{field.name}:", [type])
      end

      return new(name, parts)
    end

    combine(name, node.type_vars)
  end

  private def self.proc_type(node)
    output = node.output || Crystal::Path.new("Nil")
    combine("Proc", (node.inputs || [] of Crystal::ASTNode) + [output])
  end

  def placeholder? : Bool
    name == PLACEHOLDER
  end

  def ==(other : TypeName) : Bool
    to_s == other.to_s
  end

  # Whether every part this type states agrees with the complete type.
  # Unknown parts and omitted type arguments state nothing.
  def outline_of?(complete : TypeName) : Bool
    if placeholder?
      return true
    end

    unless name == complete.name
      return false
    end

    if name == UNION
      return covers_members?(complete)
    end

    arguments.empty? || (arguments.size == complete.arguments.size &&
      arguments.zip(complete.arguments).all? { |part, whole| part.outline_of?(whole) })
  end

  private def covers_members?(complete)
    rest = complete.arguments.dup

    # Match concrete members before an unknown one can claim them.
    arguments.sort_by(&.to_s.count(PLACEHOLDER)).each do |member|
      index = rest.index { |whole| member.outline_of?(whole) } || return false
      rest.delete_at(index)
    end

    rest.empty?
  end

  def to_s(io : IO) : Nil
    io << name
    unless arguments.empty?
      io << '('
      arguments.join(io, ", ")
      io << ')'
    end
  end
end
