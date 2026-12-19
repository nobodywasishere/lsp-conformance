recipient = "Ada"
# @0 label: binding
greeting = "💎 Hello #{recipient}!"
#                     ^ definition: binding
p greeting
# ^ hover.type: String

paragraph = <<-TEXT
  Welcome #{recipient}
  TEXT
p paragraph
# ^ hover.type: String

raw = %q(#{recipient})
p raw
# ^ hover.type: String

words = %w(one two)
p words
# ^ hover.type: Array(String)
tags = %i(one two)
p tags
# ^ hover.type: Array(Symbol)

# A command literal is type-checked without executing a command.
command_type = typeof(`echo example`)
p command_type
# ^ hover.type: String.class
