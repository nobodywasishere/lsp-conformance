class OptionList
  def alphabetical
  #   ^ edit: chronological
    1
  end
end

OptionList.new.to_s
#              ^ completion.includes: alphabetical
#              ^ after.completion.includes: chronological
