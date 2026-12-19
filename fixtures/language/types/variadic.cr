struct RowValues(*T)
  getter values : Tuple(*T)

  def initialize(*@values : *T)
  end
end

row = RowValues(Int32, String).new(1, "one")
values = row.values
p values
# ^ hover.type: Tuple(Int32, String)

def copy_fixed(values : StaticArray(T, N)) forall T, N
  StaticArray(T, N).new { |index| values[index] }
end

copied = copy_fixed(StaticArray[1_u8, 2_u8])
p copied
# ^ hover.type: StaticArray(UInt8, 2)
