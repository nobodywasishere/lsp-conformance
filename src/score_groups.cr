require "./outcome"

# Counting markers alone lets hundreds of hovers outweigh everything else.
# Group related features so each kind of question has the same weight.
class ScoreGroups
  FEATURES = {
    "Types"       => %w[hover],
    "Navigation"  => %w[definition declaration typeDefinition implementation references documentHighlight],
    "Diagnostics" => %w[diagnostic publishDiagnostics workspaceDiagnostic codeAction],
    "Completion"  => %w[completion signatureHelp],
    "Edits"       => %w[rename prepareRename formatting rangeFormatting rangesFormatting],
    "Structure"   => %w[documentSymbol workspaceSymbol prepareCallHierarchy incomingCalls outgoingCalls
      prepareTypeHierarchy supertypes subtypes foldingRange selectionRange semanticTokens semanticTokensRange
      semanticTokensDelta documentLink documentColor colorPresentation],
  }

  # Good servers differ on whether to offer these and what to show, so
  # they stay out of the average.
  EXTRAS         = "Editor extras"
  EXTRA_FEATURES = %w[inlayHint codeLens linkedEditingRange moniker inlineCompletion inlineValue
    willSaveWaitUntil onTypeFormatting]
  EXTRA_ASSERTIONS = %w[hover.documentation hover.signature hover.includes completion.documentation]

  @counts = {} of String => Hash(String, Int32)

  def self.name(check : Check) : String
    if EXTRA_FEATURES.includes?(check.feature) || EXTRA_ASSERTIONS.includes?(check.assertion)
      return EXTRAS
    end

    FEATURES.each do |name, features|
      if features.includes?(check.feature)
        return name
      end
    end

    raise "No score group for #{check.assertion}"
  end

  def add(outcomes : Array(Outcome)) : Nil
    outcomes.each do |outcome|
      counts = @counts[ScoreGroups.name(outcome.check)] ||= Hash(String, Int32).new(0)
      counts[outcome.status] += 1
    end
  end

  def empty? : Bool
    @counts.empty?
  end

  # Correct answers among those given.
  def accuracy(group : String) : Float64?
    counts = @counts[group]? || return
    share(counts, %w[pass partial wrong])
  end

  # Correct answers among all markers. The runner lacked evidence for
  # unobserved ones, so they say nothing about the server.
  def solved(group : String) : Float64?
    counts = @counts[group]? || return
    share(counts, counts.keys - ["unobserved"])
  end

  # The mean share of solved markers. Extras don't count.
  def average : Float64?
    shares = FEATURES.keys.compact_map { |group| solved(group) }
    shares.empty? ? nil : shares.sum / shares.size
  end

  private def share(counts, statuses)
    total = statuses.sum { |status| counts[status]? || 0 }
    total.zero? ? nil : (counts["pass"]? || 0) / total
  end
end
