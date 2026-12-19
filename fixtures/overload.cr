def describe_item(item : String)
  item
end

def describe_item(item : Int32)
  item.to_f
end

describe_item(42)
# ^ definition: 5
# ^ hover: Float64
