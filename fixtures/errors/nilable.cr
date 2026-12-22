label = ARGV.first?
p label.size
# ^ diagnostic: error
# ^ after.diagnostic.noErrors: true
#       ^ edit: try(&.size)
