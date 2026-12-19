if ARGV.empty?
  # @0 foldingRange: finish
  count = 40
  delivery = 2
  total = count + delivery
  puts "💎", total
  #         ^ inlineValue: total -> 42
end
# @0 label: finish
