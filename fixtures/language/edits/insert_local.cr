def edited_amount(amount : Int32)
#   ^ label: calculate
  result = amount + 1
# ^ label: local
  #        ^ edit: (display = amount.to_s; display)
  p result
  # ^ definition: local
  # ^ hover.type: Int32
  # ^ after.hover.type: String
end

edited_amount(3)
# @0 definition: calculate
