class NumericToken
  def value
    42
  end
end

class TextToken
  def value
    "text"
  end
end

alias TokenValue = NumericToken
#                  ^ edit: TextToken
payload = TokenValue.new.value
p payload
# ^ hover.type: Int32
# ^ after.hover.type: String
