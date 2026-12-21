def total_offsets(values : Array(Int32?))
  total = 0_u32
  values.each do |value|
  #               ^ label: item
    next if value.nil?
    break if value < 0
    offset = value.to_u32
  # ^ label: calculated
    #        ^ definition: item
    if offset == total
      next
    end
    p value
    # ^ hover.type: Int32
    # ^ definition: item
    p offset
    # ^ hover.type: UInt32
    # ^ definition: calculated
    total += offset
  end
  total
end

sum = total_offsets([1, nil, -1])
p sum
# ^ hover.type: UInt32
