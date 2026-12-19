require "spec"
require "../src/lifecycle_fixture"

describe LifecycleFixture do
  it "uses the declaration at the start of a source without modifying its contents" do
    text = "class Shipment2\r\nend\r\n"
    fixture = LifecycleFixture.new(text)
    fixture.symbol.should eq("Shipment2")
    fixture.text.should eq(text)
    LifecycleFixture.validate
  end

  it "rejects ambiguous or missing symbol names" do
    ["", "class", "class lowercase", "class Foo::Bar", "# class Foo"].each do |text|
      expect_raises(Exception, /named Crystal class/) { LifecycleFixture.new(text) }
    end
  end
end
