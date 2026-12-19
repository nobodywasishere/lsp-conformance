def narrow_value(value : Int32 | String | Nil)
  if !value.nil? && value.is_a?(String)
    p value
    # ^ hover.type: String
  elsif value.is_a?(Int32)
    p value
    # ^ hover.type: Int32
  else
    p value
    # ^ hover.type: Nil
  end

  unless value.nil?
    if value.responds_to?(:upcase)
      p value
      # ^ hover.type: String
    else
      p value
      # ^ hover.type: Int32
    end
  end
end

narrow_value(ARGV.empty? ? 1 : ARGV.first?)

if entry = ARGV.first?
  p entry
  # ^ hover.type: String
end

fallback = ARGV.first? || "empty"
p fallback
# ^ hover.type: String
truth = !!0
p truth
# ^ hover.type: Bool
