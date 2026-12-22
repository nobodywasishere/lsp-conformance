class ShippingAddress
#     ^ label: address
  def label(prefix : String)
  #   ^ label: label
    prefix + " Lane"
  end
end

class Shipment
  def destination
  #   ^ label: destination
    ShippingAddress.new
  # ^ definition: address
  end
end

parcel = Shipment.new
caption = parcel.destination.label("Oak")
#                ^ definition: destination
#                ^ completion.includes: destination
#                            ^ definition: label
#                            ^ completion.includes: label
#                                  ^ signatureHelp.includes: prefix
#                                  ^ inlayHint.parameter: prefix
p caption
# ^ hover.type: String
street = parcel.destination
#               ^ definition: destination
p street
# ^ hover.type: ShippingAddress
# ^ typeDefinition: address
