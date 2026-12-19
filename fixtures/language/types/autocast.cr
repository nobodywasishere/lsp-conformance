def small_integer(number : UInt8)
  number
end

def single_precision(number : Float32)
  number
end

small = small_integer(42)
p small
# ^ hover.type: UInt8
real = single_precision(1.5)
p real
# ^ hover.type: Float32
