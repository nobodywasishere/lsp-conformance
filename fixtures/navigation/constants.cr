module Limits
  MAX_SIZE = 10
# ^ label: constant
end

puts Limits::MAX_SIZE
#            ^ label: usage
#            ^ definition: constant
#            ^ references.includes: usage
