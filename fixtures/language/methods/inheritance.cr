abstract class BaseRenderer
  abstract def render : String

  def decorate(text : String)
  #   ^ label: base
    "[#{text}]"
  end
end

class HtmlRenderer < BaseRenderer
  def render : String
    decorate("HTML")
  end

  def decorate(text : String)
    super.upcase
  # ^ definition: base
  end
end

class PlainRenderer < BaseRenderer
  def render : String
    "plain"
  end
end

renderer = ARGV.empty? ? HtmlRenderer.new : PlainRenderer.new
rendered = renderer.render
p rendered
# ^ hover.type: String
