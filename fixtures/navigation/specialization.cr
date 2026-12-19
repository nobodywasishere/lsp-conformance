class RedWidget
#     ^ label: red
  def paint_red
  #   ^ label: paint
    :red
  end
end

class BlueWidget
#     ^ label: blue
  def paint_blue
    :blue
  end
end

widget = ARGV.empty? ? RedWidget.new : BlueWidget.new
if widget.is_a?(RedWidget)
  puts widget.paint_red
  #    ^ typeDefinition: red
  #           ^ definition: paint
  #           ^ completion.includes: paint_red
  #           ^ completion.excludes: paint_blue
else
  puts widget.paint_blue
  #    ^ typeDefinition: blue
  #           ^ completion.includes: paint_blue
  #           ^ completion.excludes: paint_red
end
