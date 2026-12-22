def ticket_code
#   ^ label: fallback
  "fallback"
end

[1].each do |number|
  ticket_code = number
# ^ edit: local_code = number
  p ticket_code
  # ^ label: edited_use
  # ^ hover.type: Int32
  # ^ after.hover.type: String
end

[true].each do |flag|
  ticket_code = flag
# ^ label: sibling
  p ticket_code
  # ^ label: use
  # ^ hover.type: Bool
  # ^ definition: sibling
  # ^ references: sibling, use
end
