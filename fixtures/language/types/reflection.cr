def inspect_entry(value : Int32 | String)
  maybe = value.as?(String)
  if maybe
    p maybe
    # ^ hover.type: String
  end

  if value.is_a?(Int32)
    cast = value.as(Int32)
    p cast
    # ^ hover.type: Int32
  end

  responds = value.responds_to?(:upcase)
  p responds
  # ^ hover.type: Bool
end

inspect_entry(ARGV.empty? ? "s" : 1)

type = typeof(1, 2)
p type
# ^ hover.type: Int32.class
nil_check = ARGV.first?.nil?
p nil_check
# ^ hover.type: Bool
unless ARGV.empty?
  known = ARGV.first?.not_nil!
  p known
  # ^ hover.type: String
end
