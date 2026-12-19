module Greetings
  def self.hello : String
  #        ^ label: greeting
    "Hello"
  end

  def self.welcome : String
    hello
  # ^ definition: greeting
  end
end
