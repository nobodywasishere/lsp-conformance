require "./palette"

class Brush
  def paint(color : String) : String
    color.upcase
  end
end

brush = Brush.new
puts brush.paint("#ff0000")
