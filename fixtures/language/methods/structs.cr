struct Quantity
  property amount : Int32

  def initialize(@amount : Int32)
  end

  def scaled(by multiplier : Int32) : self
    self.class.new(amount * multiplier)
  end
end

original = Quantity.new(3)
copy = original
copy.amount += 1
scaled = copy.scaled(by: 4)
p scaled
# ^ hover.type: Quantity
amount = scaled.amount
p amount
# ^ hover.type: Int32

def first_size(items : Enumerable(T)) forall T
  items.first.size
end

width = first_size(["hello"])
p width
# ^ hover.type: Int32
