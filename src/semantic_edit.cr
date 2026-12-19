require "./check"

# Replace the marked suffix of a single line. All other lines keep their
# coordinates, including when the replacement leaves invalid Crystal.
struct SemanticEdit
  getter line : Int32
  getter column : Int32
  getter original : String
  getter replacement : String

  def initialize(@line : Int32, @column : Int32, @original : String, @replacement : String) : Nil
    if original == replacement
      raise "Edit must change the source"
    end
  end

  def change(text : String, incremental : Bool, restore : Bool) : NamedTuple
    unless incremental
      return {text: restore ? text : apply(text)}
    end

    removed = restore ? replacement : original
    range = {
      start: {line: line, character: column},
      end:   {line: line, character: column + removed.to_utf16.size},
    }

    {range: range, text: restore ? original : replacement}
  end

  private def apply(text)
    lines = text.lines(chomp: false)
    row = lines[line]
    code = row.chomp
    lines[line] = code.rchop(original) + replacement + row[code.size..]

    lines.join
  end
end
