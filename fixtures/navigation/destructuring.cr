latitude, longitude = {40.7, -74.0}
# @0 label: first
#         ^ label: second
puts longitude, latitude
#    ^ label: usage
#    ^ definition: second
#    ^ references: second, usage
#    ^ rename: east -> second, usage
#               ^ definition: first
