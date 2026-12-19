inclusive = 'a'..'z'
p inclusive
# ^ hover.type: Range(Char, Char)
exclusive = 1...10
p exclusive
# ^ hover.type: Range(Int32, Int32)
startless = ..5
p startless
# ^ hover.type: Range(Nil, Int32)
endless = 5..
p endless
# ^ hover.type: Range(Int32, Nil)
