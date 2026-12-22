class BucketIndex(T)
#     ^ label: bucket
  @values = {} of String => T
# ^ label: storage

  def values
  #   ^ label: accessor
    @values
  # ^ label: stored
  end
end

ints = BucketIndex(Int32).new
#      ^ definition: bucket
texts = BucketIndex(String).new
#       ^ definition: bucket
numbers = ints.values
#      ^ inlayHint.type: Hash(String, Int32)
#         ^ typeDefinition: bucket
#              ^ label: int_call
#              ^ definition: accessor
#              ^ completion.includes: values
#              ^ references: accessor, int_call, text_call
names = texts.values
#    ^ inlayHint.type: Hash(String, String)
#             ^ label: text_call
#             ^ definition: accessor
#             ^ completion.includes: values
p numbers
# ^ hover.type: Hash(String, Int32)
p names
# ^ hover.type: Hash(String, String)
