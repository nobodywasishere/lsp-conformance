class CurrentTheme
  @theme : String?
# ^ label: field
  #        ^ edit: String = "blue"

  def theme
  #   ^ label: reader
    @theme
  # ^ definition: field
  end
end

current_value = CurrentTheme.new.theme
#                                ^ completion.includes: theme
#                                ^ definition: reader
p current_value
# ^ hover.type: String?
# ^ after.hover.type: String
