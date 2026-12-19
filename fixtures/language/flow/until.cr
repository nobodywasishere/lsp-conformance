candidate = ARGV.first?
# @0 label: initial
until candidate
#     ^ label: condition
#     ^ foldingRange: finish
  p candidate
  # ^ label: inside
  # ^ hover.type: Nil
  # ^ definition: initial
  candidate = "default"
# ^ label: assigned
end
# @0 label: finish
p candidate
# ^ label: outside
# ^ hover.type: String
# ^ references: initial, condition, inside, assigned, outside
width = candidate.size
#                 ^ completion.includes: upcase, size
p width
# ^ hover.type: Int32
