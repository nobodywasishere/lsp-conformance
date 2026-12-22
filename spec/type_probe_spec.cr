require "spec"
require "../tools/type_probe"

describe TypeProbe do
  it "checks types after a plain variable read" do
    check = Check.new(0, 2, "hover.type", "Int32")
    TypeProbe.instrument("p x", [check]).should eq(
      "p x; ConformanceProbe(typeof(x), Int32).check")
  end

  it "keeps a guarded read in the same narrowing context" do
    check = Check.new(0, 4, "hover.type", "String")
    TypeProbe.instrument("  p x if x", [check]).should eq(
      "(  p x; ConformanceProbe(typeof(x), String).check) if x")
  end

  it "checks both the inlay and the outer call, deduplicating equal types" do
    hint = Check.new(0, 6, "inlayHint.type", "String?")
    hover = Check.new(0, 15, "hover.type", "String?")
    TypeProbe.instrument("result = cache.read", [hint, hover]).should eq(
      "result = cache.read; ConformanceProbe(typeof(result), String?).check")
  end

  it "keeps different expected types as separate compiler probes" do
    hint = Check.new(0, 6, "inlayHint.type", "String?")
    hover = Check.new(0, 9, "hover.type", "String")
    TypeProbe.instrument("result = read", [hint, hover]).should eq(
      "result = read; ConformanceProbe(typeof(result), String?).check; " +
      "ConformanceProbe(typeof(result), String).check")
  end

  it "rejects positions on receivers and nested call arguments" do
    receiver = Check.new(0, 9, "hover.type", "String")
    nested = Check.new(0, 14, "hover.type", "String")
    expect_raises(Exception, /Mark a read/) do
      TypeProbe.instrument("result = cache.read", [receiver])
    end
    expect_raises(Exception, /Mark a read/) do
      TypeProbe.instrument("result = read(other())", [nested])
    end
  end

  it "rejects an inlay at the start of a binding" do
    check = Check.new(0, 0, "inlayHint.type", "String")
    expect_raises(Exception, /Mark a read/) do
      TypeProbe.instrument("result = read", [check])
    end
  end
end
