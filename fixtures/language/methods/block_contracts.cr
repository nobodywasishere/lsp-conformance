def map_quantity(amount : T, &convert : T -> U) : Array(U) forall T, U
#   ^ label: transform
  [convert.call(amount)]
end

def normalize_quantity(x : Int32, &)
#   ^ label: yielding
  yield x
end

def normalize_quantity(x : Int32)
#   ^ label: plain
  x.to_f
end

words = map_quantity(2) { |item| item.to_s }
#       ^ definition: transform
#                    ^ signatureHelp.includes: amount
p words
# ^ hover.type: Array(String)
plain = normalize_quantity(3)
#       ^ definition: plain
p plain
# ^ hover.type: Float64
converted = normalize_quantity(3) { |amount| amount > 0 }
#           ^ definition: yielding
p converted
# ^ hover.type: Bool
