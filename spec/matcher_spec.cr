require "spec"
require "../src/benchmark"

private def judge(key : String, expected : String, payload : String) : String
  check = Check.new(0, 0, key, expected)
  Matcher.judge(check, JSON.parse(payload), [] of Document)
end

describe Matcher do
  it "compares union members independently in nested generic arguments" do
    actual = {contents: {kind: "markdown", value: "```crystal\ncolumns : Hash(String|Symbol,(String | Int32))\n```"}}.to_json
    judge("hover.type", "Hash(Symbol | String, Int32 | String)", actual).should eq("pass")
    judge("hover.type", "Hash(Int32 | String, Symbol | String)", actual).should eq("wrong")
    judge("hover.type", "Hash(Symbol | String, String)", actual).should eq("wrong")

    nested = {contents: "Array(Array(Char | String | Int32))"}.to_json
    judge("hover.type", "Array(Array(Int32 | String | Char))", nested).should eq("pass")
    judge("hover.type", "Array(Char | Array(String | Int32))", nested).should eq("wrong")
    nullable = {contents: "optional : Hash(String,Nil | Int32)"}.to_json
    judge("hover.type", "Hash(String, Int32?)", nullable).should eq("pass")
    judge("hover.type", "Hash(String?, Int32)", nullable).should eq("wrong")
  end

  it "preserves fixed-array sizes and pointer element types across shorthand spellings" do
    array = {contents: "matrix : Int32[2]"}.to_json
    judge("hover.type", "StaticArray(Int32, 2)", array).should eq("pass")
    judge("hover.type", "StaticArray(Int32, 3)", array).should eq("wrong")
    pointer = {contents: "ptr : LibC::Char*"}.to_json
    judge("hover.type", "Pointer(LibC::Char)", pointer).should eq("pass")
    judge("hover.type", "Pointer(Char)", pointer).should eq("wrong")
  end

  it "recognizes bare metaclasses without treating other class methods as types" do
    %w[String.class Process::Status.class Array(Int32).class].each do |name|
      result = {contents: name}.to_json
      judge("hover.type", name, result).should eq("pass")
      judge("hover.type", name.rchop(".class"), result).should eq("wrong")
    end

    judge("hover.type", "String", {contents: "String.new"}.to_json).should eq("missing")
  end

  it "accepts spacing differences in generic type arguments" do
    result = {contents: "value : Hash(String,Array(Int32|Nil))"}.to_json
    judge("hover.type", "Hash(String, Array(Int32 | Nil))", result).should eq("pass")
    judge("hover.type", "Hash(String, Array(Int32))", result).should eq("wrong")
  end

  it "expands positional tuples and simple proc arrows without losing argument order" do
    tuple = {contents: "pair : {Char, {Int32,Int32}, Bool}"}.to_json
    judge("hover.type", "Tuple(Char, Tuple(Int32, Int32), Bool)", tuple).should eq("pass")
    judge("hover.type", "Tuple(Char, Int32, Int32, Bool)", tuple).should eq("wrong")
    named = {contents: "point : {x: Int32, y: Int32}"}.to_json
    judge("hover.type", "Tuple(Int32, Int32)", named).should eq("wrong")
    callback = {contents: "fn : Int32, String -> Bool"}.to_json
    judge("hover.type", "Proc(Int32, String, Bool)", callback).should eq("pass")
    judge("hover.type", "Proc(String, Int32, Bool)", callback).should eq("wrong")
    judge("hover.type", "Proc(String)", {contents: "fn : -> String"}.to_json).should eq("pass")
  end

  it "normalizes nilable and unordered simple unions without matching a subset" do
    ["value : String?", "(String | Nil)", "Nil | String"].each do |text|
      result = {contents: text}.to_json
      judge("hover.type", "String | Nil", result).should eq("pass")
      judge("hover.type", "String", result).should eq("wrong")
      judge("hover.type", "String | Int32 | Nil", result).should eq("wrong")
    end

    nested = {contents: "xs : Array(Int32 | String)"}.to_json
    judge("hover.type", "Int32 | String", nested).should eq("wrong")
    judge("hover.type", "String | Array(Int32)", nested).should eq("wrong")
  end

  # Hover contents captured from the five local servers. Ranges are
  # omitted because these assertions only inspect Hover.contents.
  it "matches the same top-level signature and documentation across servers" do
    responses = {
      "microlite"   => "```crystal\ndef seat_count : Int32\n```\n\nReturns the number of seats.",
      "lattice"     => "```crystal\ndef seat_count : Int32\n```\n\n---\n\nReturns the number of seats.",
      "liger"       => "```crystal\ndef seat_count : Int32\n```\n\n---\n\nReturns the number of seats.",
      "crystalline" => "```crystal\n::#seat_count() : Int32\n```\n----------\nReturns the number of seats.",
      "clear-ls"    => "```crystal\ndef seat_count() : Int32\n```\n\n→ `Int32`\n\nReturns the number of seats.",
    }

    responses.each_value do |value|
      result = {contents: {kind: "markdown", value: value}}.to_json

      judge("hover.signature", "def seat_count : Int32", result).should eq("pass")
      judge("hover.type", "Int32", result).should eq("pass")
      judge("hover.docs", "number of seats", result).should eq("pass")
      judge("hover.docs", "Int32", result).should eq("wrong")
      judge("hover.equals", value, result).should eq("pass")
    end
  end

  it "requires evidence of the generic getter's return type" do
    responses = {
      "microlite"   => {"plaintext", "def item", "missing"},
      "lattice"     => {"markdown", "```crystal\nitem : Object\n```", "wrong"},
      "liger"       => {"markdown", "```crystal\nitem : Object\n```", "wrong"},
      "crystalline" => {"markdown", "```crystal\nParcel(T)#item()\n```", "missing"},
      "clear-ls"    => {"markdown", "```crystal\ndef Parcel#item()\n```\n\n→ `Int32`\n\ngenerated by `getter`", "pass"},
    }

    responses.each_value do |(kind, value, status)|
      result = {contents: {kind: kind, value: value}}.to_json
      judge("hover.type", "Int32", result).should eq(status)
    end
  end

  it "separates a forall clause from the specialized return type" do
    [
      "def collect(item : T) : Array(Int32) forall T",
      "def collect(item : T) : Array(Int32) forall T, U",
    ].each do |signature|
      result = {contents: "```crystal\n#{signature}\n```"}.to_json
      judge("hover.type", "Array(Int32)", result).should eq("pass")
      judge("hover.type", "Array(String)", result).should eq("wrong")
      judge("hover.signature", signature, result).should eq("pass")
    end

    result = {contents: "def collect(item : T) : Array(_) forall T"}.to_json
    judge("hover.type", "Array(Int32)", result).should eq("partial")
    result = {contents: "def collect(item : T) forall T"}.to_json
    judge("hover.type", "Array(Int32)", result).should eq("missing")
  end

  it "separates inferred overload returns from argument types and prose" do
    value = "```crystal\ndef describe_item(item : Int32)\n```\n\n→ `Float64`"
    result = {contents: {kind: "markdown", value: value}}.to_json

    judge("hover.type", "Float64", result).should eq("pass")
    judge("hover.type", "Int32", result).should eq("wrong")
    judge("hover.docs", "Float64", result).should eq("wrong")
    judge("hover.includes", "→ `Float64`", result).should eq("pass")

    ["def item\nExample:\n→ `Int32`", "def item\n→ `Int32` in this example", "x = 42\n→ `Int32`"].each do |text|
      judge("hover.type", "Int32", {contents: text}.to_json).should eq("missing")
    end

    contradiction = {contents: "def item : String\n→ `Int32`"}.to_json
    judge("hover.type", "Int32", contradiction).should eq("wrong")
  end

  it "distinguishes contradictory types from outlines and absent types" do
    {
      "rows : Array(String)" => "pass",
      "rows : Array(_)"      => "partial",
      "rows : Array"         => "partial",
      "rows : Array(T)"      => "partial",
      "rows : _"             => "missing",
      "rows"                 => "missing",
      "rows = load_rows"     => "missing",
      "rows : Array(Int32)"  => "wrong",
      "rows : Set(_)"        => "wrong",
      "rows : Array(String"  => "wrong",
    }.each do |signature, status|
      judge("hover.type", "Array(String)", {contents: "```crystal\n#{signature}\n```\n\nlocal variable"}.to_json).should eq(status)
    end
  end

  it "finds the type in other common hover layouts" do
    ["Local variable\n\n```crystal\nx : Int32\n```", "```crystal\n(local variable) x : Int32\n```",
     "**x** : `Int32`", "**x**: Int32", "```crystal\nx : Int32 = 5\n```", "x : Int32 # local",
     "```\nprivate def x(y : String) : Int32\n```"].each do |text|
      judge("hover.type", "Int32", {contents: text}.to_json).should eq("pass")
      judge("hover.type", "String", {contents: text}.to_json).should eq("wrong")
    end

    prose = {contents: "Local variable\n\n```crystal\nx : Int32\n```\nCounts parcels"}.to_json
    judge("hover.docs", "Counts parcels", prose).should eq("pass")
    judge("hover.docs", "x : Int32", prose).should eq("wrong")
  end

  it "normalizes inline code and CRLF while preserving literal checks" do
    text = "`def item()`\r\n\r\n→ `Array(Int32)`\r\nDetails"
    result = {contents: text}.to_json

    judge("hover.signature", "def item", result).should eq("pass")
    judge("hover.type", "Array(Int32)", result).should eq("pass")
    judge("hover.type", "Int32", result).should eq("wrong")
    judge("hover.docs", "Details", result).should eq("pass")
    judge("hover.equals", text, result).should eq("pass")
    judge("hover.equals", "def item", result).should eq("wrong")
  end

  it "preserves explicit owners, method kinds, arguments and return types" do
    result = {contents: "def Shop::Parcel#item() : Int32"}.to_json
    judge("hover.signature", "def item : Int32", result).should eq("pass")
    judge("hover.signature", "def Shop::Parcel#item : Int32", result).should eq("pass")

    ["def Box#item : Int32", "def Shop::Parcel.item : Int32", "def item(x : String) : Int32",
     "def other : Int32", "def item : UInt32", "def item"].each do |expected|
      judge("hover.signature", expected, result).should eq("wrong")
    end
  end

  it "separates return types, argument types and documentation" do
    signature = "def convert(x : Int32) : String"
    markdown = "```crystal\n#{signature}\n```\nConverts Int32 to text."
    result = {contents: {kind: "markdown", value: markdown}}.to_json

    judge("hover.type", "Int32", result).should eq("wrong")
    judge("hover.type", "String", result).should eq("pass")
    judge("hover.signature", signature, result).should eq("pass")
    judge("hover.documentation", "Converts", result).should eq("pass")
    judge("hover.documentation", "def convert", result).should eq("wrong")
    judge("hover.docs", "Converts", result).should eq("pass")
  end

  it "handles marked strings, exact text and absent results" do
    result = %({"contents":[{"language":"crystal","value":"x : UInt32"},"Docs"]})
    judge("hover.type", "Int32", result).should eq("wrong")
    judge("hover.equals", "x : UInt32\nDocs", result).should eq("pass")
    judge("hover.empty", "true", %({"contents":[]})).should eq("pass")
    judge("definition.empty", "true", "null").should eq("pass")
    judge("hover.type", "Nil", "null").should eq("missing")
  end

  it "recognizes generic return types without picking up parameter types" do
    result = %({"contents":"def entries : Array(String)"})
    judge("hover.type", "Array(String)", result).should eq("pass")
    result = %({"contents":"def entries(key : String)"})
    judge("hover.type", "String", result).should eq("missing")
  end

  it "matches item arrays and completion lists as sets of labels" do
    items = %([{"label":"foo"},{"label":"bar"},{"label":"foo"}])
    list = %({"items":#{items},"isIncomplete":false})
    judge("completion", "bar, foo", items).should eq("pass")
    judge("completion", "foo", list).should eq("wrong")
    judge("completion.includes", "foo", list).should eq("pass")
    judge("completion.excludes", "baz", list).should eq("pass")
    judge("completion.excludes", "baz", "[]").should eq("missing")
  end

  it "rejects completion lists that ignore the receiver" do
    items = %w[size upcase tcp_nodelay?].map { |label| {label: label} }
    judge("completion.includes", "size, upcase", items.first(2).to_json).should eq("pass")
    judge("completion.includes", "size, upcase", items.to_json).should eq("wrong")
  end

  it "accepts any listed set of implementations and the queried declaration" do
    labels = {"near" => Label.new(1, 0, 1), "far" => Label.new(2, 0, 1), "other" => Label.new(3, 0, 1)}
    doc = Document.new("a.cr", "file:///a", "a\nb\nc\nd", [] of Check, labels)
    check = Check.new(0, 0, "implementation", "near | near, far")
    {[1] => "pass", [2, 1] => "pass", [0, 1] => "pass", [2] => "wrong", [1, 2, 3] => "wrong", [0] => "missing"}.each do |lines, status|
      items = lines.map { |line| {uri: doc.uri, range: {start: {line: line, character: 0}, end: {line: line, character: 1}}} }
      Matcher.judge(check, JSON.parse(items.to_json), [doc], doc).should eq(status)
    end
  end

  it "tracks each target document's current offset and rejects extra locations" do
    labels = {"target" => Label.new(0, 2, 1)}
    doc = Document.new("a.cr", "file:///a", "  x", [] of Check, labels)
    check = Check.new(0, 0, "definition", "target")
    range = {start: {line: 1, character: 2}}
    link = {targetUri: doc.uri, targetSelectionRange: range}
    extra = {targetUri: "file:///b", targetSelectionRange: range}
    result = JSON.parse([link].to_json)

    Matcher.judge(check, result, [doc]).should eq("wrong")
    doc.change(true)
    Matcher.judge(check, result, [doc]).should eq("pass")
    both = JSON.parse([link, extra].to_json)
    Matcher.judge(check, both, [doc]).should eq("wrong")
  end

  it "accepts either complete parameter rename and rejects partial or mixed edits" do
    labels = {"arg" => Label.new(0, 0, 4), "use" => Label.new(1, 0, 4), "call" => Label.new(2, 0, 4)}
    doc = Document.new("a.cr", "file:///a", "name\nname\nname", [] of Check, labels)
    check = Check.new(1, 0, "rename", "guest -> arg=name guest, use | arg, use, call")
    edits = (0..2).map do |line|
      range = {start: {line: line, character: 0}, end: {line: line, character: 4}}
      {range: range, newText: "guest"}
    end
    preserved = edits.first.merge(newText: "name guest")
    arg, usage, call = edits

    cases = [
      {[usage, preserved], "pass"},
      {[call, arg, usage], "pass"},
      {[arg, usage], "wrong"},
      {[preserved, usage, call], "wrong"},
      {[preserved, usage, usage], "wrong"},
      {edits.first(0), "missing"},
    ]

    cases.each do |(changes, status)|
      result = JSON.parse({changes: {doc.uri => changes}}.to_json)
      Matcher.judge(check, result, [doc]).should eq(status)
    end
  end

  it "checks exact rename ranges and replacements in both workspace edit forms" do
    labels = {"arg" => Label.new(0, 0, 1)}
    doc = Document.new("a.cr", "file:///a", "x", [] of Check, labels)
    check = Check.new(0, 0, "rename", "y -> arg=x y")
    range = {start: {line: 0, character: 0}, end: {line: 0, character: 1}}
    edit = {range: range, newText: "x y"}
    changes = {changes: {doc.uri => [edit]}}
    versioned = {textDocument: {uri: doc.uri}, edits: [edit]}
    result = {documentChanges: [versioned]}.to_json

    Matcher.judge(check, JSON.parse(changes.to_json), [doc]).should eq("pass")
    Matcher.judge(check, JSON.parse(result), [doc]).should eq("pass")
    wrong = JSON.parse(result.sub("x y", "y"))
    Matcher.judge(check, wrong, [doc]).should eq("wrong")
    too_long = JSON.parse(result.sub(%("character":1), %("character":2)))
    Matcher.judge(check, too_long, [doc]).should eq("wrong")
  end
end
