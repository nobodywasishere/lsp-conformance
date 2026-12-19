double = ->(value : Int32) : Int32 { value * 2 }
product = double.call(4)
puts product
#    ^ hover.type: Int32
