require "spec"
require "../src/compiler_tools"
require "../src/fixture"

private def compiler_example(source : String, &)
  File.tempfile("compiler example", ".cr") do |file|
    path = File.realpath(file.path)
    fixture = Fixture.new(path, source)
    File.write(path, fixture.text)
    doc = Document.new(path, Client.file_uri(path), fixture.text, fixture.checks, fixture.labels)
    tools = CompilerTools.new(["crystal"], File.dirname(path))
    yield tools, doc
  end
end

describe CompilerTools do
  it "converts UTF-16 offsets to one-based scalar columns and rejects split surrogates" do
    CompilerTools.column("💎éx", 0).should eq(1)
    CompilerTools.column("💎éx", 3).should eq(3)
    CompilerTools.column("💎éx", 4).should eq(4)
    expect_raises(ArgumentError) { CompilerTools.column("💎éx", 1) }
    expect_raises(ArgumentError) { CompilerTools.column("💎éx", 5) }
  end

  it "uses the exact variable at the cursor, including after supplementary characters" do
    compiler_example("price = 42\nputs \"💎\", price\n") do |tools, doc|
      check = Check.new(1, 11, "hover.type", "String")
      result = tools.query(doc, check, [doc])
      result["contents"].should eq("Int32")
      Matcher.judge(check, result, [doc]).should eq("wrong")
    end
  end

  it "reads the qualified expression instead of a similarly named local" do
    source = File.read("fixtures/generic.cr").sub("parcel.item", "item = false\nparcel.item")
    compiler_example(source) do |tools, doc|
      check = doc.checks.first
      result = tools.query(doc, check, [doc])
      result["contents"].should eq("Int32")
    end
  end

  it "does not select the matching type from conflicting specializations" do
    source = <<-CRYSTAL
      def inspect_param(input)
        p input
      end

      inspect_param(1)
      inspect_param("1")
      CRYSTAL
    compiler_example(source) do |tools, doc|
      expect_raises(CompilerTools::Unavailable, /contexts disagree/) do
        tools.query(doc, Check.new(1, 4, "hover.type", "Int32"), [doc])
      end
    end
  end

  it "does not treat a rejected source file as evidence of an empty definition" do
    compiler_example("unknown_method") do |tools, doc|
      expect_raises(CompilerTools::Unavailable, /Source rejected/) do
        tools.query(doc, Check.new(0, 0, "definition.empty", "true"), [doc])
      end
    end
  end

  it "retains every overload and converts declaration starts without using expected labels" do
    path = "fixtures/language/methods/union_dispatch.cr"
    compiler_example(File.read(path)) do |tools, doc|
      check = doc.checks.find!(&.feature.==("definition"))
      result = tools.query(doc, check, [doc])
      result.as_a.size.should eq(2)
      Matcher.judge(check, result, [doc]).should eq("pass")
    end
  end

  it "maps direct hierarchy edges in both directions" do
    compiler_example("class SuperParcel\nend\nclass SubParcel < SuperParcel\nend\n") do |tools, doc|
      queries = [
        Check.new(0, 6, "prepareTypeHierarchy", "SuperParcel"),
        Check.new(0, 6, "subtypes", "SubParcel"),
        Check.new(2, 6, "supertypes", "SuperParcel"),
      ]
      queries.each do |check|
        result = tools.query(doc, check, [doc])
        Matcher.judge(check, result, [doc]).should eq("pass")
      end
    end
  end

  it "distinguishes compiler errors from a successful empty diagnostic report" do
    compiler_example("x : Int32 = \"no\"\n") do |tools, doc|
      check = Check.new(0, 0, "diagnostic", "error")
      Matcher.judge(check, tools.query(doc, check, [doc]), [doc]).should eq("pass")
    end
    compiler_example("x = 3\n") do |tools, doc|
      check = Check.new(0, 0, "diagnostic.empty", "true")
      Matcher.judge(check, tools.query(doc, check, [doc]), [doc]).should eq("pass")
    end
  end

  it "reads the location of textual warnings alongside JSON diagnostic support" do
    compiler_example(File.read("fixtures/language/macros/deprecation.cr")) do |tools, doc|
      check = doc.checks.find!(&.feature.==("diagnostic"))
      result = tools.query(doc, check, [doc])
      Matcher.judge(check, result, [doc]).should eq("pass")
    end
  end

  it "formats through stdin without changing the compiler input file" do
    compiler_example("total=1+2") do |tools, doc|
      check = Check.new(0, 0, "formatting", "total = 1 + 2")
      Matcher.judge(check, tools.query(doc, check, [doc]), [doc]).should eq("pass")
      File.read(doc.path).should eq(doc.text)
    end
  end

  it "terminates a hung compiler" do
    compiler_example("p 1") do |_, doc|
      tools = CompilerTools.new(["/bin/sh", "-c", "exec sleep 5"], Dir.current, timeout: 50.milliseconds)
      expect_raises(Client::RequestTimeout) do
        tools.query(doc, Check.new(0, 0, "diagnostic.empty", "true"), [doc])
      end
    end
  end
end
