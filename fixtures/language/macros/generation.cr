macro define_fields(*names)
  {% for field, index in names %}
    def read_{{field.id}}
      {{index}}
    end
  {% end %}
end

class GeneratedFields
  define_fields :title, :author
end

fields = GeneratedFields.new
ordinal = fields.read_author
#                ^ completion.includes: read_author, read_title
p ordinal
# ^ hover.type: Int32

macro with_temporary(expression)
  %temporary = {{expression}}
  {% if expression.is_a?(StringLiteral) %}
    %temporary.size
  {% else %}
    %temporary.to_s
  {% end %}
end

temporary = :unchanged
size = with_temporary("name")
converted = with_temporary(123)
p size
# ^ hover.type: Int32
p converted
# ^ hover.type: String
p temporary
# ^ hover.type: Symbol
