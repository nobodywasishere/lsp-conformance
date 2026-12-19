require "./fixture"

module TargetFixture
  SOURCE = "protocol/targets/conditional.cr"

  def self.load : Hash(String, Fixture)
    source = File.read(SOURCE)
    targets = JSON.parse(File.read("protocol/targets/types.json")).as_h
    if targets.size < 2
      raise "Cross-target comparison needs at least two targets"
    end

    fixtures = {} of String => Fixture
    targets.each do |triple, types|
      unless triple.matches?(/\A[a-z0-9_]+(?:-[a-z0-9_.]+)+\z/)
        raise "Invalid target triple: #{triple}"
      end

      annotated = source.gsub(/\$(platform|processor)/) { |key| types[key[1..]].as_s }
      file = Fixture.new(SOURCE, annotated)
      unless file.checks.size == 2 && file.checks.all?(&.assertion.==("hover.type"))
        raise "#{SOURCE}: expected two target type probes"
      end
      fixtures[triple] = file
    end
    fixtures
  end
end
