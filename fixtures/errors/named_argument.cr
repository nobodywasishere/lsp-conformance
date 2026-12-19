def send_ticket(*, address : String)
  address
end

p send_ticket(email: "abc")
# ^ diagnostic: error
# ^ after.diagnostic.noErrors: true
#             ^ edit: address: "abc")
