def collect_rows(& : Int32 -> T) forall T
#   ^ label: method
  [yield 3]
end

rows = collect_rows do |number|
#      ^ definition: method
#                       ^ label: input
  p number
  # ^ definition: input
  # ^ hover.type: Int32
  number.to_s
  #      ^ edit: even?
end
p rows
# ^ hover.type: Array(String)
# ^ after.hover.type: Array(Bool)
