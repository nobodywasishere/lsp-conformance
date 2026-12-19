require "spec"
require "../src/fixture"

describe Label do
  it "stores the exact UTF-16 start and width of a Unicode identifier" do
    fixture = Fixture.new("a.cr", "𐐀name = 1\n# @0 label: target")
    label = fixture.labels["target"]

    label.line.should eq(0)
    label.column.should eq(0)
    label.width.should eq(6)
  end
end

describe Check do
  it "extracts the new name and optional per-target replacements" do
    check = Check.new(0, 0, "rename", "guest -> parameter=name guest, use")

    check.names.should eq(["parameter", "use"])
    check.replacement.should eq("guest")
    check.rename_options.should eq([{"parameter" => "name guest", "use" => "guest"}])
  end

  it "validates labels across all complete rename alternatives" do
    check = Check.new(0, 0, "rename", "guest -> arg=name guest, use | arg, use, call")
    check.validate("name")
    check.names.should eq(["arg", "use", "call"])
    check.rename_options.last.should eq({"arg" => "guest", "use" => "guest", "call" => "guest"})

    file = Fixture.new("a.cr", "x = 1\n# @0 label: x\n# @0 rename: y -> x | x, unknown")
    expect_raises(Exception, /unresolved label unknown/) do
      Project.new("", [file]).validate
    end
  end

  it "rejects empty alternatives, duplicate targets and malformed overrides" do
    ["a |", "| a", "a || b", "a | b, b", "a | b=", "a | b=c=d"].each do |targets|
      expect_raises(Exception, /rename target/) do
        Check.new(0, 0, "rename", "guest -> #{targets}").validate("name")
      end
    end
  end

  it "distinguishes empty assertions from named locations" do
    check = Check.new(0, 0, "references.empty", "true")

    check.feature.should eq("references")
    check.operator.should eq("empty")
    check.location_check?.should be_false
    check.match_set([] of String, [] of String).should eq("pass")
    check.match_set(["other"], [] of String).should eq("wrong")
  end

  it "requires all inclusions and rejects any excluded label" do
    includes = Check.new(0, 0, "definition.includes", "first, second")
    excludes = Check.new(0, 0, "definition.excludes", "first, second")

    includes.match_set(["first"], includes.names).should eq("wrong")
    includes.match_set(["second", "first", "extra"], includes.names).should eq("pass")
    excludes.match_set(["first"], excludes.names).should eq("wrong")
    excludes.match_set(["other"], excludes.names).should eq("pass")
  end
end

describe Fixture do
  it "preserves CRLF and a missing final newline when erasing markers" do
    file = Fixture.new("a.cr", "x = 42\r\n# @0 label: x\r\nputs x")

    file.text.should eq("x = 42\r\n\r\nputs x")
  end

  it "rejects labels inside names and repeated declarations" do
    expect_raises(Exception, /start an identifier/) do
      Fixture.new("a.cr", "abc\n# ^ label: suffix")
    end

    expect_raises(Exception, /Duplicate label/) do
      Fixture.new("a.cr", "abc\n# @0 label: var\n# @0 label: var")
    end
  end

  it "anchors stacked markers to UTF-16 positions and hides answers" do
    fixture = Fixture.new("a.cr", "a😀b\n# ^ label: word\n# ^ hover.type: String\nx")
    fixture.labels["word"].should eq(Label.new(0, 3, 1))
    fixture.checks.should eq([Check.new(0, 3, "hover.type", "String")])
    fixture.text.should eq("a😀b\n\n\nx")
  end

  it "supports column zero and a completion cursor after the last character" do
    fixture = Fixture.new("a.cr", "user.\n# @0 label: user\n#    ^ completion.includes: name")
    fixture.labels["user"].column.should eq(0)
    fixture.checks.first.character.should eq(5)
  end

  it "identifies the file and marker line for invalid input" do
    markers = [
      "#    ^ hover: String",
      "# @0 hover.typo: String",
      "# @0 definition:",
      "# @0 references: one,,two",
      "# @0 completion.empty: false",
      "# @0 rename: missing_arrow",
      "# @0 rename: guest -> arg=",
    ]
    markers.each do |marker|
      expect_raises(Exception, /a.cr:2:/) { Fixture.new("a.cr", "x\n#{marker}") }
    end
  end
end

describe Project do
  it "resolves forward references across files only in a shared project" do
    usage = Fixture.new("main.cr", "puts x\n#    ^ definition: target")
    declaration = Fixture.new("lib.cr", "x = 1\n# @0 label: target")
    Project.new("example", [usage, declaration]).validate

    expect_raises(Exception, /unresolved label/) do
      Project.new("", [usage, declaration]).validate
    end
    expect_raises(Exception, /duplicate label/) do
      Project.new("example", [usage, declaration, declaration]).validate
    end
  end

  it "rejects an empty test and unresolved rename targets" do
    expect_raises(Exception, /no assertions/) do
      Project.new("", [Fixture.new("a.cr", "x = 1")]).validate
    end
    expect_raises(Exception, /unresolved label/) do
      file = Fixture.new("a.cr", "x = 1\n# @0 rename: y -> unknown")
      Project.new("", [file]).validate
    end
  end
end
