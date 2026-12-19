def describe_code(code : Int32 | String) : String
  code.to_s
end

def describe_code(code : Int32) : Int32; code; end
# @0 edit:

description = describe_code(1)
puts description
#    ^ hover.type: Int32
#    ^ after.hover.type: String
