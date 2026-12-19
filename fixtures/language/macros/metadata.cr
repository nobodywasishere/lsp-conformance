class FieldSummary
  def initialize(@name : String, @value : Int32)
  end

  def fields
    {% begin %}
      {
        {% for field in @type.instance_vars %}
          {{field.name.symbolize}} => {{field.type.stringify}},
        {% end %}
      }
    {% end %}
  end
end

fields = FieldSummary.new("example", 1).fields
p fields
# ^ hover.type: Hash(Symbol, String)

macro define_identity(type)
  def identity_for_{{type.id.downcase}}(value : {{type}})
    {{ "value".id }}
  end
end

define_identity String
identity = identity_for_string("hello")
p identity
# ^ hover.type: String
