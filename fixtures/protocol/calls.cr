def report_score(player : String, points : Int32) : String
  "#{player}: #{points}"
end

puts report_score("Ada", 42)
#                 ^ signatureHelp.activeParameter: player
#                        ^ signatureHelp.activeParameter: points
#                        ^ signatureHelp.includes: points
#                        ^ inlayHint.parameter: points
#    ^ prepareCallHierarchy: report_score
#    ^ diagnostic.empty: true
