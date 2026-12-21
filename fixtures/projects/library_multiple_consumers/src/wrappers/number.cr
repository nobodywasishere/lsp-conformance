require "./box"

numeric = DataWrapper(Int32).new(8)
#         ^ definition: wrapper
count = numeric.unwrap
#       ^ typeDefinition: wrapper
#               ^ label: numeric_call
#               ^ definition: unwrap
#               ^ references: unwrap, numeric_call, text_call
p count
# ^ hover.type: Int32
