abstract class AbstractPair(A, B)
#              ^ label: pair
#              ^ implementation.includes: reverse
#              ^ subtypes: ReversedPair
  abstract def pair : Tuple(A, B)
  #            ^ implementation.includes: concrete
end

class ReversedPair(X, Y) < AbstractPair(Y, X)
#     ^ label: reverse
#     ^ supertypes: AbstractPair
#     ^ prepareTypeHierarchy: ReversedPair
#                          ^ definition: pair
  def initialize(@left : X, @right : Y)
  end

  def pair : Tuple(Y, X)
  #   ^ label: concrete
  #   ^ prepareCallHierarchy: pair
    {@right, @left}
  end
end

class NumberAndText < ReversedPair(Int32, String)
#     ^ label: leaf
#     ^ supertypes: ReversedPair
end

combo = NumberAndText.new(4, "four")
values = combo.pair
#        ^ typeDefinition: leaf
#              ^ definition: concrete
#              ^ completion.includes: pair
p values
# ^ hover.type: Tuple(String, Int32)
