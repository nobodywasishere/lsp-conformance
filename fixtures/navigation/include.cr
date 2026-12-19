module Tagged
  def tag : String
  #   ^ label: method
    "tag"
  end
end

class TaggedRecord
  include Tagged
end

TaggedRecord.new.tag
#                ^ definition: method
