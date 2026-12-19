lib LibGeometry
  alias Coordinate = Int32
  #     ^ label: coordinate
  struct Point
    x, y : Coordinate
    #      ^ definition: coordinate
  end

  union Bits
    integer : UInt32
    floating : Float32
  end

  enum Direction : UInt8
    Forward
    Reverse
  end
  MAX_POINTS = 256
end

point = LibGeometry::Point.new
p point
# ^ hover.type: LibGeometry::Point
horizontal = point.x
p horizontal
# ^ hover.type: Int32
bits = LibGeometry::Bits.new
bits.integer = 0_u32
float = bits.floating
p float
# ^ hover.type: Float32
direction = LibGeometry::Direction::Forward
p direction
# ^ hover.type: LibGeometry::Direction
limit = LibGeometry::MAX_POINTS
p limit
# ^ hover.type: Int32
