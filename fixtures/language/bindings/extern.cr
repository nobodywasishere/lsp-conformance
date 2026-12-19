@[Extern]
struct ExternalSize
#      ^ label: size
#      ^ documentSymbol.includes: ExternalSize
  getter width : UInt16, height : UInt16

  def initialize(@width : UInt16, @height : UInt16)
  end
end

lib LibSizeProbe
  fun measure(size : ExternalSize) : UInt32
  #   ^ label: measure
  #                  ^ definition: size
end

extent = ExternalSize.new(width: 4_u16, height: 3_u16)
#        ^ definition: size
width = extent.width
#              ^ completion.includes: width, height
p width
# ^ hover.type: UInt16
area = LibSizeProbe.measure(extent)
#                   ^ definition: measure
#                           ^ typeDefinition: size
#                           ^ signatureHelp.includes: size
p area
# ^ hover.type: UInt32
