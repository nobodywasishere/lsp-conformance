def combine_parts(first : String | Int32, second : String | Nil)
  case {first, second}
  when {String, String}
    p first
    # ^ hover.type: String
    p second
    # ^ hover.type: String
    first + second
  when {Int32, _}
    p first
    # ^ hover.type: Int32
    first
  else
    nil
  end
end

combined = combine_parts(ARGV.first? || 1, ARGV.last?)
p combined
# ^ hover.type: String | Int32 | Nil
