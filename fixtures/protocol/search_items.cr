class ShippingManifest
#     ^ label: manifest
#     ^ workspaceSymbol.location: ShippingManifest -> manifest
  # Returns the parcel tracking number.
  def tracking_number : Int32
    42
  end
end

shipment = ShippingManifest.new
puts shipment.tracking_number
#             ^ completion.documentation: tracking_number -> parcel tracking number
