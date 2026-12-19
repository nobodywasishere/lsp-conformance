require "./parcel"

private class ParcelStamp
#             ^ label: caller_stamp
  def self.code
    "local"
  end
end

private def parcel_key
#           ^ label: caller_key
  ParcelStamp.code
  # ^ definition: caller_stamp
end

local = parcel_key()
#       ^ definition: caller_key
p local
# ^ hover.type: String

summary = parcel_summary()
#         ^ definition: public_method
#                ^ completion.visible: parcel_summary -> parcel_secret, parcel_expand
p summary
# ^ hover.type: Tuple(Int32, String, Symbol)

receipt = ParcelReceipt.new
#         ^ definition: public_class
#               ^ completion.visible: ParcelReceipt -> ParcelSecret
p receipt
# ^ hover.type: ParcelReceipt

limit = PARCEL_LIMIT
#       ^ definition: public_constant
#              ^ completion.visible: PARCEL_LIMIT -> PARCEL_SECRET
p limit
# ^ hover.type: UInt8
