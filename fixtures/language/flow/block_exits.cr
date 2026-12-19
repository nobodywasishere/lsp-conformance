def find_entry(items : Array(String))
  items.each do |item|
    unless item.empty?
      return item
    end
  end

  nil
end

entry = find_entry(ARGV)
p entry
# ^ hover.type: String?

result = 3.times do |index|
  if index == ARGV.size
    break "found"
  end
end
p result
# ^ hover.type: String | Nil

def validate_count(text : String)
  text.to_i
rescue error : ArgumentError | OverflowError
  message = error.message
  p message
  # ^ hover.type: String?
  nil
end

count = validate_count("7")
p count
# ^ hover.type: Int32?
