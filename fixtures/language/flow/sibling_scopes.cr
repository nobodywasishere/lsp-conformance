[1, 2].each do |entry|
#               ^ label: first
  p entry
  # ^ label: number
  # ^ hover.type: Int32
  # ^ definition: first
  # ^ references: first, number
  # ^ references.excludes: second, text
  # ^ documentHighlight: first, number
  # ^ rename: amount -> first, number
end

["red", "blue"].each do |entry|
#                        ^ label: second
  p entry
  # ^ label: text
  # ^ hover.type: String
  # ^ definition: second
  # ^ definition.excludes: first
  # ^ references: second, text
  # ^ documentHighlight: second, text
  # ^ rename: colour -> second, text
end
