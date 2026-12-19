def unpack_entries(*values, **options)
  p values
  # ^ hover.type: Tuple(Int32, String)
  limit = options[:limit]
  p limit
  # ^ hover.type: UInt8
  {values[1], limit}
end

arguments = {1, "one"}
options = {limit: 4_u8}
unpacked = unpack_entries(*arguments, **options)
p unpacked
# ^ hover.type: Tuple(String, UInt8)

def combine_entries(first, *rest, final)
  {first, rest, final}
end

combined = combine_entries('a', 1, 2, final: true)
p combined
# ^ hover.type: Tuple(Char, Tuple(Int32, Int32), Bool)
