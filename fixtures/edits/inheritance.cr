class FirstParent
  def origin : String
  #   ^ label: first
    "one"
  end
end

class SecondParent
  def origin : String
  #   ^ label: second
    "two"
  end
end

class ChildRecord < FirstParent
#                   ^ edit: SecondParent
end

puts ChildRecord.new.origin
#                    ^ definition: first
#                    ^ after.definition: second
