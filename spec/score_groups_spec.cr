require "spec"
require "../src/score_groups"
require "../src/fixture"

private def outcomes(assertion : String, *statuses : String) : Array(Outcome)
  statuses.map { |status| Outcome.new("a.cr", Check.new(0, 0, assertion, "x"), status) }.to_a
end

describe ScoreGroups do
  it "assigns a group to every assertion in the fixtures" do
    checks = Project.load_all.flat_map(&.files).flat_map(&.checks)
    checks.map { |check| ScoreGroups.name(check) }.uniq!.sort!.should eq(
      (ScoreGroups::FEATURES.keys + [ScoreGroups::EXTRAS]).sort)
    expect_raises(Exception, /No score group/) { ScoreGroups.name(Check.new(0, 0, "unknown", "x")) }
  end

  it "keeps documentation apart from inferred types" do
    ScoreGroups.name(Check.new(0, 0, "hover.type", "Int32")).should eq("Types")
    ScoreGroups.name(Check.new(0, 0, "hover.documentation", "x")).should eq(ScoreGroups::EXTRAS)
  end

  it "separates accuracy from the share of solved markers" do
    groups = ScoreGroups.new
    groups.empty?.should be_true
    groups.add(outcomes("hover.type", "pass", "wrong", "missing", "unsupported", "unobserved"))
    groups.accuracy("Types").should eq(0.5)
    groups.solved("Types").should eq(0.25)
    groups.accuracy("Edits").should be_nil

    groups.add(outcomes("rename", "missing", "unobserved"))
    groups.accuracy("Edits").should be_nil
    groups.solved("Edits").should eq(0.0)
  end

  it "weights each group equally and leaves extras out of the average" do
    groups = ScoreGroups.new
    groups.average.should be_nil
    groups.add(outcomes("hover.type", "pass", "pass", "pass", "pass"))
    groups.add(outcomes("rename", "wrong"))
    groups.add(outcomes("codeLens", "missing"))
    groups.average.should eq(0.5)
  end
end
