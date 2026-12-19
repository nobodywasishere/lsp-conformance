choice = rand < 0.5 ? 42 : "answer"
if choice.is_a?(String)
  puts choice
  #    ^ hover.type: String
else
  puts choice
  #    ^ hover.type: Int32
end
