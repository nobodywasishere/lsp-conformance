require "./widgets/**"

puts Widgets::Button.new.label
#             ^ definition: button
#                        ^ definition: button_label
puts Widgets::Icon.new.label
#             ^ definition: icon
#                      ^ definition: icon_label
