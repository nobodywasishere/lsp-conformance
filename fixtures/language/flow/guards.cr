def guard_message(value : String?)
  if value.nil?
    return "empty"
  end

  p value
  # ^ hover.type: String
  value.upcase
end

label = guard_message(ARGV.first?)
p label
# ^ hover.type: String

maybe = ARGV.first?
size = maybe && maybe.size
p size
# ^ hover.type: Int32?

def with_default(value : String?)
  value ||= "none"
  p value
  # ^ hover.type: String
end

with_default(ARGV.first?)
