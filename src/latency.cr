module Latency
  def self.percentiles(samples : Array(Float64)) : Tuple(Float64?, Float64?, Float64?)
    sorted = samples.sort
    {50, 95, 99}.map do |percent|
      sorted[(sorted.size * percent - 1) // 100] unless sorted.empty?
    end
  end
end
