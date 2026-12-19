def format_entry(for user : String, count = 1, *, urgent : Bool = false)
#   ^ label: formatter
  p user
  # ^ hover.type: String
  p count
  # ^ hover.type: Int32
  p urgent
  # ^ hover.type: Bool
  "#{user}: #{count}"
end

entry = format_entry(for: "Ada", urgent: true)
#       ^ definition: formatter
p entry
# ^ hover.type: String

def without_label(text : String)
  text.size
end
length = without_label("abc")
p length
# ^ hover.type: Int32
