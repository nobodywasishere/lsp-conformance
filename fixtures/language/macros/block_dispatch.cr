macro emit_token(value, &block)
#     ^ label: emitter
  {% if block %}
    {{yield value}}
  {% else %}
    {{value}}
  {% end %}
end

direct = emit_token(3)
#        ^ definition: emitter
p direct
# ^ hover.type: Int32
wrapped = emit_token(3) { |x| {{x}}.to_s }
#         ^ definition: emitter
p wrapped
# ^ hover.type: String
