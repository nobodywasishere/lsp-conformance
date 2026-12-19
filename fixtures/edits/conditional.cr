def conditional_value(flag : Bool)
  fallback = false
  fallback = flag
#            ^ edit: "yes" if flag
  fallback
end

value = conditional_value(ARGV.empty?)
p value
# ^ hover.type: Bool
# ^ after.hover.type: Bool | String
