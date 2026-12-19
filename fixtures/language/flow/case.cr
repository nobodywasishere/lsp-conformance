def classify_result(value : Bool | String)
  case value
  in String
    p value
    # ^ hover.type: String
    value.size
  in Bool
    p value
    # ^ hover.type: Bool
    value ? 1 : 0
  end
end

count = classify_result(ARGV.empty? ? false : "item")
p count
# ^ hover.type: Int32

description = case {count, ARGV.size}
              when {0, _} then :zero
              when {_, 1} then :single
              else              :other
              end
p description
# ^ hover.type: Symbol

category = case count
           when .even? then "even"
           else             "odd"
           end
p category
# ^ hover.type: String
