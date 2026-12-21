class BatchEntry
#     ^ label: entry
  def weight
  #   ^ label: weight
    7
  end
end

def in_batch(value : BatchEntry, &)
#   ^ label: object_case
  yield value
end

def in_batch(value : String, &)
#   ^ label: string_case
  yield value
end

weight = in_batch(BatchEntry.new) do |row|
#        ^ definition: object_case
#                                     ^ label: block_arg
  p row
  # ^ definition: block_arg
  # ^ hover.type: BatchEntry
  # ^ typeDefinition: entry
  row.weight
  #   ^ definition: weight
  #   ^ completion.includes: weight
end
p weight
# ^ hover.type: Int32

capital = in_batch("tag") do |row|
#         ^ definition: string_case
  p row
  # ^ hover.type: String
  row.upcase
  #   ^ completion.includes: upcase
end
p capital
# ^ hover.type: String
