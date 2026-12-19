fee = 40
fee_total = fee + 2
puts "💎", fee
#            ^ inlineCompletion: puts "💎", fee_total
puts "💎", fee_total
#         ^ inlineValue: fee_total -> 42

def subtotal(units : Int32)
  unit = 3
  unit_price = unit * units
  puts unit
#          ^ inlineCompletion.automatic: puts unit_price
  puts unit_price
#      ^ inlineValue: unit_price -> 12
end

subtotal(4)
