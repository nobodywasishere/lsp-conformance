class ParcelNote
  def initialize(@caption : String)
  #              ^ label: field
  end
end

note = ParcelNote.new("fragile")
caption = note.@caption
#              ^ label: direct
#              ^ definition: field
#              ^ references: field, direct, shorthand
#              ^ documentHighlight: field, direct, shorthand
p caption
# ^ hover.type: String
captions = [note].map(&.@caption)
#                       ^ label: shorthand
#                       ^ definition: field
p captions
# ^ hover.type: Array(String)
