optional = ARGV.first?
p optional
# ^ hover.type: String?

mixed = ARGV.empty? ? 42 : "value"
p mixed
# ^ hover.type: Int32 | String
maybe_number = mixed.as?(Int32)
p maybe_number
# ^ hover.type: Int32?

choice = if optional
           1_u16
         elsif ARGV.empty?
           :empty
         end
p choice
# ^ hover.type: UInt16 | Symbol | Nil

def either(flag : Bool)
  if flag
    return "early"
  end
  false
end

joined = either(ARGV.empty?)
p joined
# ^ hover.type: Bool | String
