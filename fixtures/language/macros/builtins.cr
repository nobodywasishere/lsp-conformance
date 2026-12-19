class FeatureSwitch
  property? active : Bool = false
  getter! title : String

  def initialize(@title : String)
  end

  @[AlwaysInline]
  def enabled?
    active?
  end
end

feature = FeatureSwitch.new("beta")
feature.active = true
enabled = feature.enabled?
title = feature.title
p enabled
# ^ hover.type: Bool
p title
# ^ hover.type: String

def source_location(file = __FILE__, line = __LINE__, directory = __DIR__)
  {file, line, directory}
end
location = source_location
p location
# ^ hover.type: Tuple(String, Int32, String)
