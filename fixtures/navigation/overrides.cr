class ParentMessage
  def message
  #   ^ label: inherited
    "parent"
  end
end

class ChildMessage < ParentMessage
  def message
  #   ^ label: overridden
    super + "!"
  # ^ definition: inherited
  end
end

puts ChildMessage.new.message
#                     ^ definition: overridden
#                     ^ definition.excludes: inherited
puts ParentMessage.new.message
#                      ^ definition: inherited
