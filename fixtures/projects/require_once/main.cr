require "./parts/*"
require "./parts/base"

puts PartCounter.new.count
#                    ^ definition: counter
#                    ^ label: call
#                    ^ references: counter, call
#                    ^ rename: amount -> counter, call
