def ticket_cost(base : Int32, *, tax : Int32)
  base + tax
end

puts ticket_cost(12,tax: 3)
# @0 formatting: puts ticket_cost(12, tax: 3)
# @0 rangeFormatting: puts ticket_cost(12, tax: 3)
# @0 rangesFormatting: puts ticket_cost(12, tax: 3)
# @0 willSaveWaitUntil: puts ticket_cost(12, tax: 3)
#                          ^ onTypeFormatting: ) -> puts ticket_cost(12, tax: 3)
