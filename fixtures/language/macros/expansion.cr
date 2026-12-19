macro wrap_block(&block)
  {% for index in 1..2 %}
    {{yield index}}
  {% end %}
end

values = [] of Int32
wrap_block do |index|
  values << {{index}}
end
first = values.first
p first
# ^ hover.type: Int32

class DynamicReader
  macro method_missing(call)
    {{call.name.stringify}}
  end
end

dynamic = DynamicReader.new.missing_field
p dynamic
# ^ hover.type: String
