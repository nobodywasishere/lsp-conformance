require "spec"
require "../src/latency"

describe Latency do
  it "uses nearest ranks in p50, p95, p99 order" do
    Latency.percentiles((1..100).map(&.to_f).reverse!).should eq({50.0, 95.0, 99.0})
    Latency.percentiles((1..7).map(&.to_f)).should eq({4.0, 7.0, 7.0})
  end

  it "leaves percentiles unavailable when no queries ran" do
    Latency.percentiles([] of Float64).should eq({nil, nil, nil})
  end
end
