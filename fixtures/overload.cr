def describe_item(item : String)
  item
end

def describe_item(item : Int32)
#   ^ label: integer
  item.to_f
end

describe_item(42)
# ^ definition: integer
# ^ hover.type: Float64
