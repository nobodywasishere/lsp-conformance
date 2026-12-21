abstract class ReadingSource
#              ^ label: base
#              ^ implementation.includes: meter, gauge
  abstract def measure : Int32
  #            ^ implementation.includes: first, second
end

class ReadingMeter < ReadingSource
#     ^ label: meter
#                    ^ definition: base
  def measure : Int32
  #   ^ label: first
    1
  end
end

class ReadingGauge < ReadingSource
#     ^ label: gauge
#                    ^ definition: base
  def measure : Int32
  #   ^ label: second
    2
  end
end

def read_source(source : ReadingSource)
#                        ^ definition: base
  source.measure
  #      ^ completion.includes: measure
end

meter = ReadingMeter.new
gauge = ReadingGauge.new
p meter.measure
#       ^ definition: first
#       ^ definition.excludes: second
p gauge.measure
#       ^ definition: second
#       ^ definition.excludes: first
reading = read_source(ARGV.empty? ? meter : gauge)
p reading
# ^ hover.type: Int32
