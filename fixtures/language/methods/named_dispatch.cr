def locate_record(*, id : Int32)
#   ^ label: by_id
  id.to_s
end

def locate_record(*, name : String)
#   ^ label: by_name
  name.size
end

by_name = locate_record(name: "Ada")
#         ^ definition: by_name
p by_name
# ^ hover.type: Int32
by_id = locate_record(id: 42)
#       ^ definition: by_id
p by_id
# ^ hover.type: String

def summarize_values(*items : Int32)
  items.sum
end

def summarize_values(item : Int32)
  item.to_s
end

single = summarize_values(4)
p single
# ^ hover.type: String
many = summarize_values(4, 5)
p many
# ^ hover.type: Int32
