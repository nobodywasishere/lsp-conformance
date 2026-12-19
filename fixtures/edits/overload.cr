def pick_label(value : Int32 | String) : String
#   ^ label: general
  value.to_s
end

def pick_label(value : Int32) : String
#   ^ label: specific
#                      ^ edit: Float64) : String
  "number"
end

puts pick_label(42)
#    ^ definition: specific
#    ^ after.definition: general
