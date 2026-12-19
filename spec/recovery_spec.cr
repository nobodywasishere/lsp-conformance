require "spec"
require "compiler/crystal/syntax"
require "../src/fixture"

describe "Crystal recovery examples" do
  it "leaves the checked expression in a complete prefix before an invalid trailing statement" do
    paths = Dir["fixtures/recovery/*.cr"]
    paths.should_not be_empty
    paths.each do |path|
      file = Fixture.new(path, File.read(path))
      edit = file.edit || raise "Missing edit in #{path}"
      changed = edit.change(file.text, false, false)[:text]
      complete, separator, fragment = changed.rpartition("; ")
      separator.should eq("; ")
      fragment.strip.should_not be_empty
      Crystal::Parser.parse(complete)
      expect_raises(Crystal::SyntaxException) { Crystal::Parser.parse(changed) }

      target = file.after_checks.first
      target.character.should be < complete.lines[target.line].to_utf16.size
      complete.should_not eq(file.text.rstrip)
    end
  end
end
