def parse_fields(fields : {name: String, age: Int32})
  fields[:name]
end

def try_pair(pair : {String, Int32}?)
  pair.try(&.[1])
end

name = parse_fields({name: "Ada", age: 42})
p name
# ^ hover.type: String
maybe_age = try_pair(ARGV.empty? ? nil : {"Ada", 42})
p maybe_age
# ^ hover.type: Int32?

matrix : Int32[2] = StaticArray[1, 2]
p matrix
# ^ hover.type: StaticArray(Int32, 2)

def tap_object(value : T, &block : T -> U) forall T, U
  block.call(value)
end

answer = tap_object(42) { |value| value.to_s }
p answer
# ^ hover.type: String
