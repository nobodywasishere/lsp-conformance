def double_price(price : Int32) : Int32
#   ^ foldingRange: finish
#                ^ label: parameter
  price + price
# ^ label: first
#         ^ label: second
# ^ documentHighlight: parameter, first, second
end
# @0 label: finish

amount = double_price(7)
# @0 label: binding
#     ^ inlayHint.includes: Int32
puts amount
#    ^ label: use
#    ^ prepareRename: use
#    ^ selectionRange: use
#    ^ documentHighlight: binding, use
#    ^ semanticTokens: variable
