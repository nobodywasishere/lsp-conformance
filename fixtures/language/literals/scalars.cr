absence = nil
p absence
# ^ hover.type: Nil

enabled = false
p enabled
# ^ hover.type: Bool

letter = '\u{1F48E}'
p letter
# ^ hover.type: Char

state = :"ready to go"
p state
# ^ hover.type: Symbol

pattern = /(?<code>\d+)/i
p pattern
# ^ hover.type: Regex

if match = pattern.match("ID: 12")
  capture = match["code"]
  p capture
  # ^ hover.type: String
end
