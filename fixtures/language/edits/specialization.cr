class IndexSlot(T)
#     ^ label: type
  def entries
  #   ^ label: accessor
    [] of T
  end
end

slot = IndexSlot(Int32).new
#      ^ definition: type
#                ^ edit: String).new
contents = slot.entries
#               ^ definition: accessor
#               ^ completion.includes: entries
p contents
# ^ hover.type: Array(Int32)
# ^ after.hover.type: Array(String)
