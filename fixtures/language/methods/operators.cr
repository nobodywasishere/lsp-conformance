struct PixelOffset
  getter x : Int32

  def initialize(@x : Int32)
  end

  def +(other : self) : self
    PixelOffset.new(x + other.x)
  end

  def [](axis : Symbol)
    x
  end

  def -
    PixelOffset.new(-x)
  end
end

offset = PixelOffset.new(1) + PixelOffset.new(2)
p offset
# ^ hover.type: PixelOffset
coordinate = offset[:x]
p coordinate
# ^ hover.type: Int32
inverse = -offset
p inverse
# ^ hover.type: PixelOffset
