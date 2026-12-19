class NorthStation
  def arrival
  #   ^ label: north
    1
  end
end

class SouthStation
  def arrival
  #   ^ label: south
    2
  end
end

puts NorthStation.new.arrival
#                     ^ label: northern_call
#                     ^ definition: north
#                     ^ references: north, northern_call
#                     ^ rename: departure -> north, northern_call
puts SouthStation.new.arrival
#                     ^ label: southern_call
#                     ^ definition: south
#                     ^ references: south, southern_call
