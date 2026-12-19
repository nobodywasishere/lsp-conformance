prefix = "number:"
# @0 label: outer
[1, 2].each do |number|
  puts prefix + number.to_s
  #    ^ label: inner
  #    ^ definition: outer
  #    ^ references: outer, inner
  #    ^ rename: heading -> outer, inner
end
