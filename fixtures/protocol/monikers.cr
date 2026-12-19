class EastGate
  def enter
  #   ^ label: east
    1
  end
end

class WestGate
  def enter
  #   ^ label: west
    2
  end
end

puts EastGate.new.enter
#                 ^ moniker.same: east
#                 ^ moniker.different: west
puts WestGate.new.enter
#                 ^ moniker.same: west
#                 ^ moniker.different: east
