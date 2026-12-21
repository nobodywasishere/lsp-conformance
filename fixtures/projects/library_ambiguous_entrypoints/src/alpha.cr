require "./shared"

alpha = UtilityKey.new.encoded
#       ^ definition: shared
#                      ^ label: first
#                      ^ definition: encode
#                      ^ completion.includes: encoded
p alpha
# ^ hover.type: String
