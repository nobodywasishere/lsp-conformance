def append_unit(value : Int32)
  value.to_s
end

def append_unit(value : String)
  value
end

p append_unit(true)
# ^ diagnostic: error
# ^ after.diagnostic.noErrors: true
#             ^ edit: "yes")
