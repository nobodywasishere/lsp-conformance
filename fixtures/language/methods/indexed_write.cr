class ScoreTable
  def initialize
    @scores = Hash(Symbol, Int32).new(0)
  end

  def [](name : Symbol)
    @scores[name]
  end

  def []?(name : Symbol)
    @scores[name]?
  end

  def []=(name : Symbol, points : Int32)
    @scores[name] = points
    "stored"
  end

  def bonus=(amount : Int32)
  #   ^ label: setter
    @scores[:bonus] = amount
  end
end

scores = ScoreTable.new
stored = scores[:opening] = 4
p stored
# ^ hover.type: String
scores[:opening] += 2
points = scores[:opening]
p points
# ^ hover.type: Int32
optional = scores[:extra]?
p optional
# ^ hover.type: Int32?
scores.bonus = 2
#      ^ definition: setter
