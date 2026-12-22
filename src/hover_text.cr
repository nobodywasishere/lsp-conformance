require "./type_name"

# The parts of a hover that fixtures check. LSP leaves the layout to the
# server, so find a signature and its type in the common arrangements.
class HoverText
  # Crystal API notation uses Owner#method, Owner.method or ::#method.
  RECEIVER = /\A(?:(?:::)?[A-Z]\w*(?:::[A-Z]\w*)*(?:\([^()\n]*\))?[#.]|::#)/
  METHOD   = /\A(?:(?:private|protected|abstract) )*def /

  getter signature : String
  getter documentation : String
  @inferred : String?

  def initialize(text : String) : Nil
    @signature, docs = sections(text.gsub("\r\n", "\n"))

    # Only a standalone return annotation immediately after a method
    # signature counts. Never search the documentation for a type.
    if method? && (arrow = docs.match(/\A→[ \t]+`([^`\n]+)`[ \t]*(?:\n|\z)/))
      @inferred = arrow[1]
      docs = docs[arrow.end..].strip
    end

    @documentation = docs
  end

  # Text before a code block describes the symbol, as in "Local variable".
  private def sections(text)
    if fence = text.match(/^```[^\n]*\n([\s\S]*?)\n```(?=\n|\z)/m)
      return {fence[1].strip, "#{text[0...fence.begin]}#{text[fence.end..]}".strip}
    end

    signature, _, docs = text.partition('\n')
    signature = signature.strip.gsub(/`([^`]+)`/, "\\1").gsub(/\*\*([^*]+)\*\*/, "\\1")
    {signature, docs.strip}
  end

  def method? : Bool
    HoverText.method?(signature)
  end

  def self.method?(signature : String) : Bool
    !signature.includes?('\n') && (signature.matches?(METHOD) || signature.matches?(RECEIVER))
  end

  # The written type, or nothing when the hover only repeats a name or an
  # assignment. That is missing information, not a false answer.
  def type : String?
    declared_type || @inferred || bare_type
  end

  private def line
    (signature.lines.first? || "").sub(/\A\([a-z ]+\)\s+/, "")
  end

  # Only consider a trailing type, never an argument type or prose.
  private def declared_type
    depth = 0

    line.each_char_with_index do |char, index|
      case char
      when '(', '{', '[' then depth += 1
      when ')', '}', ']' then depth -= 1
      when ':'
        if depth.zero? && line[index + 1]?.try(&.whitespace?)
          type = line[index + 1..].strip
          # The forall clause belongs to the method signature, not its
          # return type. Keep it intact for hover.signature comparisons.
          if method?
            type = type.sub(/\s+forall\s+[A-Z]\w*(?:\s*,\s*[A-Z]\w*)*\z/, "")
          end
          return type
        end
      end
    end

    nil
  end

  private def bare_type
    # A bare metaclass looks like an owner-qualified method signature.
    if method? && !line.matches?(/\A(?:::)?[A-Z]\w*(?:::[A-Z]\w*)*(?:\(.+\))?\.class\z/)
      return
    end

    if line.matches?(/\A(?:[A-Z]|::|\{|\()/)
      line
    end
  end

  def matches_signature?(expected : String) : Bool
    unless method? && HoverText.method?(expected)
      return signature == expected
    end

    wanted = expected.sub(METHOD, "")
    actual = signature.sub(METHOD, "")

    if owner = wanted.match(RECEIVER)
      unless actual.starts_with?(owner[0])
        return false
      end
    end

    method_body(actual) == method_body(wanted)
  end

  private def method_body(name)
    name.sub(RECEIVER, "").sub(/\A(\w+[?!]?)\(\)(?= : |\z)/, "\\1")
  end
end
