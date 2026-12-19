def never_called
  message = "hello"
# ^ label: message
  puts message
  #    ^ hover.type: String
  #    ^ definition: message
end
