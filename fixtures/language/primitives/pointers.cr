storage = uninitialized Int32
# @0 label: storage
storage = 7
address = pointerof(storage)
#                   ^ definition: storage
p address
# ^ hover.type: Pointer(Int32)
pointed = address.value
p pointed
# ^ hover.type: Int32
bytes = address.as(UInt8*)
p bytes
# ^ hover.type: Pointer(UInt8)

buffer = Slice(UInt16).new(2, 0_u16)
buffer.unsafe_put(0, 42_u16)
element = buffer.unsafe_fetch(0)
p element
# ^ hover.type: UInt16
