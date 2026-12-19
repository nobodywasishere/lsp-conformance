escaped = "line\n\t\u0041\x42#{1 + 2}"
p escaped
# ^ hover.type: String
literal = <<-'RAW'
  #{no_interpolation}
  RAW
p literal
# ^ hover.type: String
character = '\u0041'
p character
# ^ hover.type: Char

fragment = "word"
regex = %r(^(#{fragment})/(.+)$)im
p regex
# ^ hover.type: Regex
if "word/example" =~ regex
  first = $1
  p first
  # ^ hover.type: String
  optional = $2?
  p optional
  # ^ hover.type: String?
end

named = {"first name": "Ada", age: 42}
first_name = named["first name"]
p first_name
# ^ hover.type: String
