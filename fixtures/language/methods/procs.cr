def label_number(number : Int32)
#   ^ label: formatter
  number.to_s
end

formatter = ->label_number(Int32)
#             ^ definition: formatter
p formatter
# ^ hover.type: Proc(Int32, String)
word = "abc"
bound = ->word.size
length = bound.call
p length
# ^ hover.type: Int32

prefix = "count: "
# @0 label: captured
display = ->(n : Int32) { prefix + formatter.call(n) }
#                         ^ label: usage
#                         ^ rename: header -> captured, usage
formatted = display.call(10)
p formatted
# ^ hover.type: String

pairs = [{1, "one"}, {2, "two"}]
lengths = pairs.map { |(id, word)| id + word.size }
p lengths
# ^ hover.type: Array(Int32)
