module DefaultTheme
  def shade : String
  #   ^ label: light
    "light"
  end
end

module AlternateTheme
  def shade : String
  #   ^ label: dark
    "dark"
  end
end

class PreviewTheme
  include DefaultTheme
  #       ^ edit: AlternateTheme
end

puts PreviewTheme.new.shade
#                     ^ definition: light
#                     ^ after.definition: dark
