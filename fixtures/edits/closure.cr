start = 10
#       ^ edit: 1.5
advance = ->(step : Int32) { start + step }
next_value = advance.call(1)
p next_value
# ^ hover.type: Int32
# ^ after.hover.type: Float64
