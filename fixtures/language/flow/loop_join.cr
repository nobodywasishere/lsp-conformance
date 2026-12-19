current = 0
while ARGV.size > 1
  current = ARGV.pop
  p current
  # ^ hover.type: String
end
p current
# ^ hover.type: String | Int32

answer = while value = ARGV.shift?
           break value.size
         end
p answer
# ^ hover.type: Int32?
