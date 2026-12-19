lib LibCallback
  alias Compare = Int32, Int32 -> Int32
  fun compare(a : Int32, b : Int32, callback : Compare) : Int32
  #   ^ label: compare
end

callback = ->(a : Int32, b : Int32) { a <=> b }
p callback
# ^ hover.type: Proc(Int32, Int32, Int32)
order = LibCallback.compare(1, 2, callback)
#                   ^ definition: compare
p order
# ^ hover.type: Int32
