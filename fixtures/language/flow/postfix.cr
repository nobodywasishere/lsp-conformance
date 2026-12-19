def postfix_label(item : String | Int32)
  p item if item.is_a?(String)
  # ^ hover.type: String
  p item unless item.is_a?(String)
  # ^ hover.type: Int32
  p item
  # ^ hover.type: String | Int32

  return :number if item.is_a?(Int32)

  p item
  # ^ hover.type: String
  item.upcase
end

label = postfix_label(ARGV.first? || 0)
p label
# ^ hover.type: Symbol | String

def postfix_size(entry : String?)
  return nil unless entry

  p entry
  # ^ hover.type: String
  entry.size
end

size = postfix_size(ARGV.first?)
p size
# ^ hover.type: Int32?

word = ARGV.first?
length = word.size if word
p length
# ^ hover.type: Int32?

description = :missing
description = word.upcase unless word.nil?
p description
# ^ hover.type: Symbol | String

entries = [ARGV.first?, ARGV.last?]
entries.each do |candidate|
  next unless candidate

  p candidate
  # ^ hover.type: String
  break if candidate.empty?
end

first_size = loop do
  current = entries.shift?
  break :done unless current
  next if current.empty?

  p current
  # ^ hover.type: String
  break current.size
end
p first_size
# ^ hover.type: Symbol | Int32
