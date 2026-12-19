class LayoutExample
  def initialize(@count : Int32)
  end
end

bytes = sizeof(Int64)
p bytes
# ^ hover.type: Int32
instance_bytes = instance_sizeof(LayoutExample)
p instance_bytes
# ^ hover.type: Int32
alignment = alignof(Int64)
p alignment
# ^ hover.type: Int32
instance_alignment = instance_alignof(LayoutExample)
p instance_alignment
# ^ hover.type: Int32
offset = offsetof(LayoutExample, @count)
p offset
# ^ hover.type: Int32
