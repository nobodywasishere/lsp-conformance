# A comment mentioning unique_phrase must not be renamed.
unique_phrase = "start"
# @0 label: binding
literal = "unique_phrase"
raw = %q(#{unique_phrase})
interpolated = "#{unique_phrase}"
#                 ^ label: interpolation
#                 ^ definition: binding
puts unique_phrase, literal, raw, interpolated
#    ^ label: usage
#    ^ references: binding, interpolation, usage
#    ^ rename: new_phrase -> binding, interpolation, usage
