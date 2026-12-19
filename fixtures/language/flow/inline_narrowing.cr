def print_order(units : Int32?)
  if units
    total = units * 5
    total_cents = total * 100
    puts total
    #         ^ inlineCompletion: puts total_cents
    puts total_cents
    #    ^ inlineValue: total_cents -> 1500
  end
end

print_order(3)
print_order(nil)
