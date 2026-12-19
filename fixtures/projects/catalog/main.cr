require "./product"

puts Product.new.price
#                ^ label: call
#                ^ definition: method
#                ^ references: method, call
#                ^ rename: cost -> method, call
