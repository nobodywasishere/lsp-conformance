class ActiveScreen
#     ^ label: active
end

class InactiveScreen
#     ^ label: inactive
end

screen = ActiveScreen.new
#        ^ edit: InactiveScreen.new
p screen
# ^ typeDefinition: active
# ^ after.typeDefinition: inactive
