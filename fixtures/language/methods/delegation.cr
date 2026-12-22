class DeliveryWindow
  getter duration : Int32

  def initialize(@duration : Int32)
  #   ^ label: numeric
  end

  def initialize(hours : String)
  #   ^ label: textual
    initialize(hours.to_i * 60)
  # ^ definition: numeric
  end
end

window = DeliveryWindow.new("2")
#                           ^ signatureHelp.includes: hours
#                           ^ signatureHelp.activeParameter: hours
#                           ^ inlayHint.parameter: hours
minutes = window.duration
#                ^ completion.includes: duration
p minutes
# ^ hover.type: Int32
