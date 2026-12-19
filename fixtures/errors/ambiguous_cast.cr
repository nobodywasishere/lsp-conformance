def encode_octet(n : Int8)
  n
end

def encode_octet(n : UInt8)
  n
end

octet = encode_octet(1)
#       ^ diagnostic: error
#       ^ after.diagnostic.noErrors: true
#                    ^ edit: 1_u8)
