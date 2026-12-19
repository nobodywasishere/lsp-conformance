class ShippingAddress
  @street : String

  def initialize(road : String)
  #   ^ diagnostic: error
  #   ^ after.diagnostic.noErrors: true
    @road = road
  # ^ edit: @street = road
  end

  def street
    @street
  end
end

p ShippingAddress.new("Elm").street
