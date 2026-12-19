binary = 0b1010_i8
p binary
# ^ hover.type: Int8
octal = 0o755_u16
p octal
# ^ hover.type: UInt16
hex = 0xff_u8
p hex
# ^ hover.type: UInt8
negative = -32_000_i16
p negative
# ^ hover.type: Int16
unsigned = 42_u32
p unsigned
# ^ hover.type: UInt32
wide = 2_147_483_648
p wide
# ^ hover.type: Int64
mask = 1_u64 << 32
p mask
# ^ hover.type: UInt64
signed128 = -1_i128
p signed128
# ^ hover.type: Int128
unsigned128 = 1_u128
p unsigned128
# ^ hover.type: UInt128
single = 1.25_f32
p single
# ^ hover.type: Float32
scientific = 6.02e23
p scientific
# ^ hover.type: Float64
