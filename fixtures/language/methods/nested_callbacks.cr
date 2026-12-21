def render_batch(items : Array(Int32), &transform : Int32 -> String)
#                                       ^ label: captured
  items.map do |item|
  #             ^ label: input
    [item].map do |copy|
   # ^ definition: input
    #              ^ label: inner
      line = transform.call(copy)
      #      ^ label: used
      #      ^ definition: captured
      #      ^ references: captured, used
      #      ^ rename: format_item -> captured, used
      #                ^ completion.includes: call
      #                     ^ definition: inner
      p line
      # ^ hover.type: String
      line
    end
  end
end

groups = render_batch([1, 2]) { |n| n.to_s }
p groups
# ^ hover.type: Array(Array(String))
