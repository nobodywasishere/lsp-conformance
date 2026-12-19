def greet_person(name : String) : String
#                ^ label: parameter
  "Hello, #{name}"
  #         ^ label: usage
  #         ^ definition: parameter
  #         ^ rename: guest -> parameter=name guest, usage | parameter, usage
end

puts greet_person("Ada")
