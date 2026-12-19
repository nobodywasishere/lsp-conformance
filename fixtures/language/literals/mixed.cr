entries = [1, "two", '三']
p entries
# ^ hover.type: Array(Int32 | String | Char)

reserved = [1, 2] of Int32 | Float64
p reserved
# ^ hover.type: Array(Int32 | Float64)

columns = {:width => 10, "title" => "Map"}
p columns
# ^ hover.type: Hash(Symbol | String, Int32 | String)

optional = {"first" => nil, "last" => 42}
p optional
# ^ hover.type: Hash(String, Int32?)

matrix = [entries]
p matrix
# ^ hover.type: Array(Array(Int32 | String | Char))
