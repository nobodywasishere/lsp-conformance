prefix = "value"
# @0 label: outer
[1, 2].each do |number|
#               ^ label: item
  ["a"].each do |suffix|
  #              ^ label: ending
    puts prefix, number, suffix
    #    ^ definition: outer
    #            ^ label: inner_use
    #            ^ definition: item
    #            ^ rename: digit -> item, inner_use
    #                    ^ definition: ending
  end
end
