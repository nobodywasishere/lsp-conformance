require "spec"
require "../src/fixture"

# An exact set of locations is wrong as soon as one use is forgotten.
# Require a label on every identifier that shares the queried name, even
# if it refers to something else, so that omitting it is a decision.
# Edited text cannot carry a label; the edit marker itself accounts for it.
module LabelScan
  ASSERTIONS = %w[references documentHighlight rename]
  IDENTIFIER = /[\p{L}_][\p{L}\p{N}_]*/

  def self.unlabelled(files : Array(Fixture)) : Array(String)
    files.flat_map do |file|
      names = file.checks.select(&.assertion.in?(ASSERTIONS)).compact_map do |check|
        word_at(file.text.lines[check.line], check.character)
      end

      names.uniq.flat_map { |name| missing(files, name) }
    end.uniq!
  end

  private def self.missing(files, name)
    files.flat_map do |file|
      labels = file.labels.values.map { |label| {label.line, label.column} }
      file.edit.try { |edit| labels << {edit.line, edit.column} }
      uses(file, name).reject { |line, starts| starts.any? { |start| labels.includes?({line, start}) } }
        .map { |line, _| "#{file.path}:#{line + 1} #{name}" }
    end
  end

  # A label on a field may point at the sigil or at the name.
  private def self.uses(file, name)
    file.text.lines.each_with_index.flat_map do |line, index|
      if line.lstrip.starts_with?('#')
        next [] of Tuple(Int32, Array(Int32))
      end

      line.scan(IDENTIFIER).select(&.[0].==(name)).map do |match|
        start = line[0...match.begin].to_utf16.size
        sigils = line[0...match.begin][/@*\z/].size
        {index, [start, start - sigils]}
      end
    end.to_a
  end

  private def self.word_at(line, character)
    line.scan(IDENTIFIER) do |match|
      start = line[0...match.begin].to_utf16.size
      if character.in?(start...(start + match[0].to_utf16.size))
        return match[0]
      end
    end
  end
end

describe LabelScan do
  it "reports uses that an exact set may have forgotten" do
    source = "count = 1\n# @0 label: count\n# @0 references: count\np count\n# count"
    LabelScan.unlabelled([Fixture.new("a.cr", source)]).should eq(["a.cr:4 count"])

    labelled = source.sub("p count", "p count\n# ^ label: use")
    LabelScan.unlabelled([Fixture.new("a.cr", labelled)]).should be_empty
  end

  it "accepts partial sets and labels on a field's sigil" do
    partial = "count = 1\n# @0 label: count\n# @0 references.includes: count\np count"
    LabelScan.unlabelled([Fixture.new("a.cr", partial)]).should be_empty

    field = "  @name = name\n# ^ label: field\n#         ^ label: input\n#         ^ references: input"
    LabelScan.unlabelled([Fixture.new("a.cr", field)]).should be_empty
  end

  it "finds no unlabelled uses in the fixtures" do
    groups = Project.load_all.flat_map do |project|
      project.name.empty? ? project.files.map { |file| [file] } : [project.files]
    end

    groups.flat_map { |files| LabelScan.unlabelled(files) }.should be_empty
  end
end
