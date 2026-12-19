sum = 1 + 2 * 3 ** 2
p sum
# ^ hover.type: Int32
fraction = 5 / 2
p fraction
# ^ hover.type: Float64
floor = 5 // 2
p floor
# ^ hover.type: Int32
bits = (~0_u8 & 3_u8) | 8_u8
p bits
# ^ hover.type: UInt8
wrapped = 255_u8 &+ 1_u8
p wrapped
# ^ hover.type: UInt8
between = 0 < sum < 100
p between
# ^ hover.type: Bool
order = "a" <=> "b"
p order
# ^ hover.type: Int32
