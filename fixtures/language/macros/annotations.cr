annotation FieldTag
end

@[Deprecated("Use NewOptions")]
class LegacyOptions
end

class NewOptions
  @[FieldTag(key: "enabled")]
  @enabled : Bool

  def initialize(@enabled)
  end

  @[NoInline]
  def tagged
    {% for field in @type.instance_vars %}
      {% if tag = field.annotation(FieldTag) %}
        return { {{tag[:key]}}, @{{field.name}} }
      {% end %}
    {% end %}
  end
end

tagged = NewOptions.new(true).tagged
p tagged
# ^ hover.type: Tuple(String, Bool)

lib LibPackedMessage
  @[Packed]
  struct Header
    kind : UInt8
    length : UInt32
  end
end

header = LibPackedMessage::Header.new
length = header.length
p length
# ^ hover.type: UInt32
