abstract class AbstractMeter
#              ^ implementation.includes: concrete
  abstract def reading : Int32
  #            ^ implementation.includes: override
end

class DigitalMeter < AbstractMeter
#     ^ label: concrete
  def reading : Int32
  #   ^ label: override
    12
  end
end

meter = DigitalMeter.new
puts meter.reading
#    ^ typeDefinition: concrete
#          ^ definition: override
