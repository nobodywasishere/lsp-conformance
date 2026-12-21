require "./box"

labelled = DataWrapper(String).new("x")
#          ^ definition: wrapper
caption = labelled.unwrap
#                  ^ label: text_call
#                  ^ definition: unwrap
#                  ^ completion.includes: unwrap
p caption
# ^ hover.type: String
