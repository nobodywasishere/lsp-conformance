def route_value(value : Number)
#   ^ label: numeric
  :number
end

def route_value(value : Int32)
#   ^ label: integer
  value.to_s
end

whole = route_value(12)
#       ^ definition: integer
#       ^ definition.excludes: numeric
p whole
# ^ hover.type: String
decimal = route_value(1.5)
#         ^ definition: numeric
p decimal
# ^ hover.type: Symbol

def route_value(value : String, &)
#   ^ label: yielding
  yield value
end

measured = route_value("abc", &.size)
#          ^ definition: yielding
p measured
# ^ hover.type: Int32
