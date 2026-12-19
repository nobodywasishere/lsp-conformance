require "./compiler_tools"

class CompilerSuite
  FEATURES = %w[definition declaration formatting prepareTypeHierarchy supertypes subtypes]

  getter counts = Hash(String, Int32).new(0)
  getter features = Hash(String, Hash(String, Int32)).new { |hash, key| hash[key] = Hash(String, Int32).new(0) }
  getter snapshots = Hash(String, Int32).new(0)

  def initialize(@tools : CompilerTools, @docs : Array(Document), @shared_labels : Bool, @output : IO? = nil) : Nil
  end

  def run : Nil
    @docs.each do |doc|
      scope = @shared_labels ? @docs : [doc]
      doc.checks.each do |check|
        status = score(doc, check, scope)
        counts[status] += 1
        features[check.feature][status] += 1
      end

      doc.after_checks.each do |target|
        source = scope.find!(&.edit)
        verify_edit(source, doc, target, scope)
      end
    end
  end

  private def supported?(check)
    FEATURES.includes?(check.feature) || check.assertion == "hover.type" ||
      (check.feature == "diagnostic" && check.operator != "related")
  end

  private def verify_edit(source, doc, target, scope)
    unless supported?(target)
      snapshots["unsupported"] += 1
      return
    end

    path = CompilerTools.path(source)
    begin
      source.semantic_change(false, false)
      File.write(path, source.current_text)
      snapshots[score(doc, target, scope, "after.")] += 1
    ensure
      source.semantic_change(false, true)
      File.write(path, source.current_text)
    end
    snapshots[score(doc, target.baseline(doc.checks), scope, "undo.")] += 1
  end

  private def score(doc, check, scope, prefix = "")
    detail = ""
    if supported?(check)
      begin
        result = @tools.query(doc, check, scope)
        status = Matcher.judge(check, result, scope, doc)
        if status == "wrong"
          detail = " #{result.to_json[0, 180]}"
        end
      rescue ex : CompilerTools::Unavailable
        status = "unobserved"
        detail = " #{ex.message}"
      end
    else
      status = "unsupported"
    end

    @output.try &.puts "  #{doc.path}:#{check.line + 1} #{prefix}#{check.assertion} → #{check.expected}: #{status}#{detail}"
    status
  end
end
