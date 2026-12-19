def shipping_total(base : Int32)
  tax_cents = 12
  base + tax_cents
end

total_cents = shipping_total(30)
p total_cent
# @0 codeAction.fix: p total_cents
# @0 diagnostic: error
# @0 after.diagnostic.noErrors: true
# ^ edit: total_cents
