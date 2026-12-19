def describe_item(value : Int32)
#   ^ label: numeric
  value.to_s
end

def describe_item(value : String)
#   ^ label: textual
  value.size
end

def describe_item(value : Symbol)
  false
end

item = ARGV.first? || 42
#      ^ edit: :item
result = describe_item(item)
#        ^ definition: numeric, textual
p result
# ^ hover.type: Int32 | String
# ^ after.hover.type: Bool
