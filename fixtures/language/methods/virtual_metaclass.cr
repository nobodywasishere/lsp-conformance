class ShippingRate
#     ^ label: base
#     ^ prepareTypeHierarchy: ShippingRate
#     ^ subtypes: ExpressRate
  def self.cost
  #        ^ label: standard
    1
  end
end

class ExpressRate < ShippingRate
#     ^ label: child
#     ^ supertypes: ShippingRate
#     ^ workspaceSymbol.location: ExpressRate -> child
#                   ^ definition: base
  def self.cost
  #        ^ label: express
    1.5
  end
end

rate = ARGV.empty? ? ShippingRate.new : ExpressRate.new
price = rate.class.cost
#                  ^ definition: standard, express
#                  ^ completion.includes: cost
p price
# ^ hover.type: Int32 | Float64
