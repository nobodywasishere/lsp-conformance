def independent : Nil
  amount = "separate"
  puts amount
  #    ^ label: unrelated
end

amount = 42
# @0 label: declaration
puts amount
#    ^ label: use
#    ^ definition: declaration
#    ^ hover.type: Int32
#    ^ rename: credit_total -> declaration, use
independent
