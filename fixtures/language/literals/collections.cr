require "set"

empty = [] of String
p empty
# ^ hover.type: Array(String)
coordinates = {1, 2.5, "north"}
p coordinates
# ^ hover.type: Tuple(Int32, Float64, String)
details = {title: "map", scale: 3}
scale = details[:scale]
p scale
# ^ hover.type: Int32

table = {"answer" => 42}
p table
# ^ hover.type: Hash(String, Int32)
defaulted = {} of Symbol => Bool
flag = defaulted.fetch(:flag, false)
p flag
# ^ hover.type: Bool

unique = Set{1, 2, 3}
p unique
# ^ hover.type: Set(Int32)
slice = Bytes[1, 2, 3]
byte = slice[1]
p byte
# ^ hover.type: UInt8
fixed = StaticArray[1, 2, 3]
p fixed
# ^ hover.type: StaticArray(Int32, 3)
