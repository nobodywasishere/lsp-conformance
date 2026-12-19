def parse_count(text : String)
  begin
    number = text.to_i
  rescue error : ArgumentError
    p error
    # ^ hover.type: ArgumentError
    0
  else
    number + 1
  ensure
    p text
    # ^ hover.type: String
  end
end

parsed = parse_count("7")
p parsed
# ^ hover.type: Int32
recovered = "bad".to_i rescue 0
p recovered
# ^ hover.type: Int32

def required_title(title : String?)
  title || raise ArgumentError.new("missing title")
end

title = required_title("example")
p title
# ^ hover.type: String
