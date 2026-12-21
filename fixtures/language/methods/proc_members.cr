class ParcelFactoryItem
#     ^ label: item
end

def make_item(&factory : -> ParcelFactoryItem)
#              ^ label: callback
#                           ^ definition: item
  built = factory.call
  #       ^ label: invocation
  #       ^ definition: callback
  #       ^ references: callback, invocation
  #       ^ rename: build -> callback, invocation
  #               ^ completion.includes: call
  p built
  # ^ hover.type: ParcelFactoryItem
  # ^ typeDefinition: item
  built
end

produced = make_item { ParcelFactoryItem.new }
p produced
# ^ hover.type: ParcelFactoryItem

render_count = ->(amount : Int32) { amount.to_s }
# @0 label: renderer
rendered = render_count.call(42)
#          ^ definition: renderer
#                       ^ completion.includes: call
#                            ^ signatureHelp.activeParameter: 0
p rendered
# ^ hover.type: String
