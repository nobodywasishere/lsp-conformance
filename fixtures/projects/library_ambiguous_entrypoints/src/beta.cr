require "./shared"

beta = UtilityKey.new.encoded
#      ^ definition: shared
#                     ^ label: second
#                     ^ definition: encode
#                     ^ references: encode, first, second
p beta
# ^ hover.type: String
