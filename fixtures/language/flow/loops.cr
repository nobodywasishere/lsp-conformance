index = 0
# @0 label: counter
while index < 3
  index += 1
  if index == 1
    next
  end
  p index
  # ^ definition: counter
  # ^ hover.type: Int32
end

until index.zero?
  index -= 1
end

found = loop do
  break "done"
end
p found
# ^ hover.type: String

selected = [1, 2].map do |number|
  if number.even?
    next :even
  end
  :odd
end
p selected
# ^ hover.type: Array(Symbol)
