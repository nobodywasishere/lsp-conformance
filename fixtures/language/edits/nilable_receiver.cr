def first_word
#   ^ label: method
  ARGV.first
# ^ edit: ARGV.first?
end

word = first_word
# @0 label: value
#      ^ definition: method
p word
# ^ hover.type: String
# ^ after.hover.type: String?
if word
  p word
  # ^ hover.type: String
  # ^ definition: value
  word.upcase
  #    ^ completion.includes: upcase
end
