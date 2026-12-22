require "../src/check"

# Compile the type observed at a marker without requiring the LSP server
# to agree with itself. Restrict call markers to the outermost call of a
# simple assignment, whose value is the selected method's result.
class TypeProbe
  READ   = /\A(\s*(?:p|puts) )(\w+)( (?:if|unless) .+)?\z/
  ASSIGN = /\A(\s*)([a-z_]\w*) = (.+)\z/
  CALL   = /\A(?:[a-z_]\w*\.)?([a-z_]\w*[?!]?)(?:\([^()]*\))?\z/

  def self.instrument(code : String, checks : Array(Check)) : String
    probes = checks.map { |check| expression(code, check) }.uniq!
    if probes.empty?
      return code
    end

    if read = code.match(READ)
      if suffix = read[3]?
        return "(#{read[1]}#{read[2]}; #{probes.join("; ")})#{suffix}"
      end
    end

    "#{code}; #{probes.join("; ")}"
  end

  private def self.expression(code : String, check : Check) : String
    if check.assertion == "hover.type" &&
       (read = code.match(READ)) && check.character == read[1].size
      return probe(read[2], check)
    end

    if assign = code.match(ASSIGN)
      if check.assertion == "inlayHint.type" &&
         check.character == assign.end(2)
        return probe(assign[2], check)
      end

      if check.assertion == "hover.type" && (call = assign[3].match(CALL))
        start = assign.begin(3) + call.begin(1)
        finish = assign.begin(3) + call.end(1)

        if check.character >= start && check.character < finish
          return probe(assign[2], check)
        end
      end
    end

    raise "Mark a read, a simple assigned call's method name, " +
          "or an assignment binding's inlay"
  end

  private def self.probe(name : String, check : Check) : String
    "ConformanceProbe(typeof(#{name}), #{check.expected}).check"
  end
end
