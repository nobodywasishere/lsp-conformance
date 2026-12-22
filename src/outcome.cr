require "json"
require "./check"

# One marker's result. The first answer arrives right after its file
# opens, while the server may still be indexing. The status is the answer
# once the server had time to settle.
class Outcome
  getter path : String
  getter check : Check
  getter first : String
  property status : String

  def initialize(@path : String, @check : Check, @first : String) : Nil
    @status = @first
  end

  def to_json(json : JSON::Builder) : Nil
    {path: path, line: check.line, character: check.character, assertion: check.assertion,
     expected: check.expected, first: first, status: status}.to_json(json)
  end
end
