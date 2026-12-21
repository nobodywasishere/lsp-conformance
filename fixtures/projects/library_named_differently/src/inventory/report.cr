class InventoryReport
  def total
  #   ^ label: total
    stock = InventoryItem.new
    #       ^ definition: item
    value = stock.count
    #       ^ typeDefinition: item
    #             ^ label: read
    #             ^ definition: count
    #             ^ completion.includes: count
    #             ^ references: count, read
    #             ^ rename: quantity -> count, read
    p value
    # ^ hover.type: Int32
    # ^ after.hover.type: String
    value
  end
end
