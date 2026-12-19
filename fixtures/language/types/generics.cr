module FirstEntry(T)
  abstract def first : T

  def wrap
    [first]
  end
end

class EntryBox(T)
  include FirstEntry(T)
  getter first : T

  def initialize(@first : T)
  end
end

class TextBox < EntryBox(String)
end

texts = TextBox.new("x").wrap
p texts
# ^ hover.type: Array(String)
box = EntryBox.new([1_u16])
p box
# ^ hover.type: EntryBox(Array(UInt16))
element = box.first.first
p element
# ^ hover.type: UInt16

def build_pair(a : T, b : U) : Tuple(T, U) forall T, U
  {a, b}
end

pair = build_pair(false, 4.2)
p pair
# ^ hover.type: Tuple(Bool, Float64)
