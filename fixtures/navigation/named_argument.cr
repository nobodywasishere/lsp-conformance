def welcome(name : String) : String
#           ^ label: parameter
  "Hello, #{name}"
  #         ^ label: usage
  #         ^ rename: guest -> parameter=name guest, usage | parameter, usage, caller
end

puts welcome(name: "Ada")
#            ^ label: caller
