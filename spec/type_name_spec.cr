require "spec"
require "../src/type_name"

private def parse(text : String) : TypeName
  TypeName.parse(text) || raise "Not a type: #{text}"
end

describe TypeName do
  it "treats Crystal's shorthand and full spellings as equal" do
    {
      "String?"                         => "::String | ::Nil",
      "Int32"                           => "::Int32",
      "Tuple(Int32, String?)"           => "{Int32, String | Nil}",
      "Int32 | String | Nil"            => "(Int32 | String)?",
      "Array(Int32) | Nil"              => "Array(Int32)?",
      "Array(Int32) | String"           => "(String | Array(Int32))",
      "Union(Int32, String)"            => "String|Int32",
      "Slice(UInt8)"                    => "Bytes",
      "Hash(String, Int32)"             => "Hash(String,Int32)",
      "Proc(Int32, String)"             => "Int32 -> String",
      "Proc(Array(Int32), Int32, Bool)" => "(Array(Int32), Int32 -> Bool)",
      "Proc(String)"                    => "-> String",
      "Proc(Int32, Nil)"                => "Int32 ->",
      "NamedTuple(a: Int32, b: String)" => "{a: Int32, b: String}",
      "StaticArray(Int32, 2)"           => "Int32[2]",
      "Pointer(LibC::Char)"             => "LibC::Char*",
      "Foo::Bar.class"                  => "::Foo::Bar.class",
      "Vehicle"                         => "Vehicle+",
    }.each do |first, second|
      (parse(first) == parse(second)).should be_true
    end
  end

  it "keeps different types apart" do
    {
      "Int32"                      => "UInt32",
      "String"                     => "String?",
      "Foo"                        => "Foo.class",
      "Tuple(Int32, String)"       => "{String, Int32}",
      "Tuple(Int32, Int32)"        => "{x: Int32, y: Int32}",
      "NamedTuple(a: Int32)"       => "{b: Int32}",
      "Hash(String, Int32?)"       => "Hash(String?, Int32)",
      "Proc(String, Int32)"        => "Int32 -> String",
      "StaticArray(Int32, 2)"      => "Int32[3]",
      "LibGeometry::Point"         => "Point",
      "Array(Char | Array(Int32))" => "Array(Array(Char | Int32))",
    }.each do |first, second|
      (parse(first) == parse(second)).should be_false
    end
  end

  it "accepts a value or comment after a type and nothing else" do
    TypeName.parse("Int32 = 5").to_s.should eq("Int32")
    TypeName.parse("Int32 # local").to_s.should eq("Int32")
    ["", "String.new", "value", "Int32 in this example", "Array(", "~Int32", "42 +"].each do |text|
      TypeName.parse(text).should be_nil
    end
  end

  it "recognizes an outline whose stated parts all agree" do
    {
      "Array(_)"         => "Array(String)",
      "Array(T)"         => "Array(String)",
      "Array"            => "Array(String)",
      "Hash(String, ?)"  => "Hash(String, Int32)",
      "Tuple(?, ?)"      => "Tuple(Int32, String)",
      "?.class"          => "Process::Status.class",
      "_ | Nil"          => "Int32?",
      "_ | Array(Int32)" => "Array(Int32) | String",
    }.each do |outline, complete|
      parse(outline).outline_of?(parse(complete)).should be_true
    end

    {
      "Array(_)"                 => "Set(String)",
      "Hash(Int32, _)"           => "Hash(String, Int32)",
      "Tuple(_)"                 => "Tuple(Int32, String)",
      "_ | Nil"                  => "Int32 | String | Nil",
      "Array(Int32)"             => "Array(String)",
      "Tuple(_, String, Symbol)" => "Tuple(Int32, Bool, Symbol)",
    }.each do |outline, complete|
      parse(outline).outline_of?(parse(complete)).should be_false
    end
  end
end
