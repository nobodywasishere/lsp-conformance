def byte_limit(limit : UInt8)
  limit
end

value = byte_limit(256)
#       ^ diagnostic: error
#       ^ after.diagnostic.noErrors: true
#                  ^ edit: 255)
