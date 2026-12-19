enum DeliveryMode
  Local
  Remote
end

def zone(mode : DeliveryMode)
  case mode
# ^ diagnostic: error
# ^ after.diagnostic.noErrors: true
  in .local? then :near
  #  ^ edit: .local?, .remote? then :valid
  end
end

p zone(DeliveryMode::Local)
