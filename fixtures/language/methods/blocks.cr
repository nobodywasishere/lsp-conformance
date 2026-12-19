def visit_pairs(&)
  yield 1, "one"
end

def forward_pairs(&block : Int32, String -> String)
  visit_pairs(&block)
end

label = forward_pairs do |number, word|
  p number
  # ^ hover.type: Int32
  p word
  # ^ hover.type: String
  word * number
end
p label
# ^ hover.type: String

def capture_transform(&block : Int32 -> String)
  block
end

transform = capture_transform { |x| x.to_s }
p transform
# ^ hover.type: Proc(Int32, String)
result = transform.call(1)
p result
# ^ hover.type: String
