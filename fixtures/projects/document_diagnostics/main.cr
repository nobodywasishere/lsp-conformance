require "./amount"

quantity : Int32 = parcel_count
# @0 diagnostic.related: amount -> error
#                  ^ diagnostic: error
#                  ^ after.diagnostic.noErrors: true
puts quantity
