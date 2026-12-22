class TopLabel
  def label_text
  #   ^ label: top
  #   ^ rename: caption -> top, call
  #   ^ after.rename: caption -> top
    "title"
  end
end

class SideLabel
  def label_text
  #   ^ label: side
    "side"
  end
end

section = TopLabel.new
#         ^ edit: SideLabel.new
p section.label_text
#         ^ label: call
#         ^ definition: top
