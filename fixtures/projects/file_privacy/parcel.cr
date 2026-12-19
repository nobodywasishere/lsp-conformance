private class ParcelStamp
#             ^ label: library_stamp
  def self.code
    42
  end
end

private def parcel_key
#           ^ label: library_key
  ParcelStamp.code
  # ^ definition: library_stamp
end

private class ParcelSecret
#             ^ label: secret_class
  def self.value
    "inside"
  end
end

private def parcel_secret
#           ^ label: secret_method
  ParcelSecret.value
  # ^ definition: secret_class
end

private macro parcel_expand
#             ^ label: secret_macro
  :expanded
end

private PARCEL_SECRET = 9_u8
#       ^ label: secret_constant

PARCEL_LIMIT = PARCEL_SECRET
# @0 label: public_constant
#              ^ definition: secret_constant

class ParcelReceipt
#     ^ label: public_class
end

def parcel_summary
#   ^ label: public_method
  key = parcel_key()
  #     ^ definition: library_key
  text = parcel_secret()
  #      ^ definition: secret_method
  #             ^ completion.includes: parcel_secret
  tag = parcel_expand()
  #     ^ definition: secret_macro
  {key, text, tag}
end
