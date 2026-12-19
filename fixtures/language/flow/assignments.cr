left, right = 1, "text"
left, right = right, left
p left
# ^ hover.type: String
p right
# ^ hover.type: Int32

head, *middle, tail = {1, 'a', 'b', true}
p head
# ^ hover.type: Int32
p middle
# ^ hover.type: Tuple(Char, Char)
p tail
# ^ hover.type: Bool

counter = total = 4
counter += 1
total &*= 2
p counter
# ^ hover.type: Int32
p total
# ^ hover.type: Int32

slot : String? = ARGV.first?
slot ||= "fallback"
p slot
# ^ hover.type: String
