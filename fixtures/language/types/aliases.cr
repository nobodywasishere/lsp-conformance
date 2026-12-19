alias JsonEntry = String | Int32 | Nil
#     ^ label: entry
alias Formatter = Int32 -> String
#     ^ label: formatter

def format_json(value : JsonEntry, transform : Formatter)
#                       ^ definition: entry
#                                              ^ definition: formatter
  case value
  when Int32 then transform.call(value)
  when String then value
  else "null"
  end
end

json = format_json(42, ->(item : Int32) { item.to_s })
p json
# ^ hover.type: String

def tag_type(type : Int32.class)
  type.new(42)
end
tag = tag_type(Int32)
p tag
# ^ hover.type: Int32
