def render_item(&block : Int32 -> String)
  block.call(2)
end

label = render_item { |item| item + 1 }
#       ^ diagnostic: error
#       ^ after.diagnostic.noErrors: true
#                            ^ edit: item.to_s }
