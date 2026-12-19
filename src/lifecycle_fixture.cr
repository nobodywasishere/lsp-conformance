class LifecycleFixture
  SOURCES = %w[created open changed inserted primary secondary display]

  getter text : String
  getter symbol : String

  def initialize(@text : String) : Nil
    header = text.lines.first? || ""
    match = header.match(/\Aclass ([A-Z][a-zA-Z0-9_]*)\z/) || raise "Expected a named Crystal class on the first line"
    @symbol = match[1]
  end

  def self.load(name : String) : self
    new(File.read("protocol/lifecycle/#{name}.cr"))
  end

  def self.validate : Nil
    symbols = SOURCES.map { |name| load(name).symbol }
    unless symbols.uniq.size == symbols.size
      raise "Lifecycle fixtures must declare distinct symbols"
    end
  end
end
