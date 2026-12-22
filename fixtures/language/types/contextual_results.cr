# Return types depend on the particular call, rather than the last
# specialization visited by the editor.
def collect_item(item : T) forall T
#   ^ label: collect
  [item]
end

def index_item(item : T) forall T
#   ^ label: index
  {"item" => item}
end

struct ValueBox(T)
  getter value : T

  def initialize(@value : T)
  end
end

def box_item(item : T) forall T
#   ^ label: factory
  ValueBox.new(item)
end

def capture_items(*items : *T) forall T
#   ^ label: capture
  items
end

numbers = collect_item(1)
#      ^ inlayHint.type: Array(Int32)
#         ^ definition: collect
#         ^ hover.type: Array(Int32)
words = collect_item("word")
#    ^ inlayHint.type: Array(String)
#       ^ definition: collect
#       ^ hover.type: Array(String)
numbers_by_key = index_item(1)
#             ^ inlayHint.type: Hash(String, Int32)
#                ^ definition: index
#                ^ hover.type: Hash(String, Int32)
words_by_key = index_item("word")
#           ^ inlayHint.type: Hash(String, String)
#              ^ definition: index
#              ^ hover.type: Hash(String, String)
number_box = box_item(1)
#            ^ definition: factory
#            ^ hover.type: ValueBox(Int32)
word_box = box_item("word")
#          ^ definition: factory
#          ^ hover.type: ValueBox(String)
captured = capture_items(1, "word")
#          ^ definition: capture
#          ^ hover.type: Tuple(Int32, String)
#       ^ inlayHint.type: Tuple(Int32, String)

p numbers
# ^ hover.type: Array(Int32)
p words
# ^ hover.type: Array(String)
p numbers_by_key
# ^ hover.type: Hash(String, Int32)
p words_by_key
# ^ hover.type: Hash(String, String)
p number_box
# ^ hover.type: ValueBox(Int32)
p word_box
# ^ hover.type: ValueBox(String)
p captured
# ^ hover.type: Tuple(Int32, String)
