require "spec"
require "compiler/crystal/syntax"
require "../src/fixture"

# Use Crystal's parser on the marker-free buffers sent to servers. Count
# syntax in the written source, before expansion and normalization.
private class SyntaxInventory < Crystal::Visitor
  getter seen = Set(String).new

  def visit(node : Crystal::ASTNode) : Bool
    seen << node.class.name
    true
  end

  def missing : Array(String)
    {% begin %}
      concrete = [
        {% for node in Crystal::ASTNode.all_subclasses.reject(&.abstract?) %}
          {{ node.stringify }},
        {% end %}
      ]
      concrete - seen.to_a
    {% end %}
  end
end

describe SyntaxInventory do
  it "visits operands and direct field reads without treating text as syntax" do
    inventory = SyntaxInventory.new
    Crystal::Parser.parse(%(asm("" :: "r"(note.@title)); "{% verbatim do %}")).accept(inventory)
    inventory.seen.should contain("Crystal::ReadInstanceVar")
    inventory.seen.should contain("Crystal::AsmOperand")
    inventory.missing.should contain("Crystal::MacroVerbatim")
  end

  it "covers every concrete node of the installed Crystal parser in baseline sources" do
    inventory = SyntaxInventory.new
    Project.load_all.each do |project|
      project.files.each do |file|
        Crystal::Parser.parse(file.text).accept(inventory)
      rescue ex : Crystal::SyntaxException
        fail "#{file.path}: #{ex.message}"
      end
    end
    inventory.missing.should be_empty
  end
end
