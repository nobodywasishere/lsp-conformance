def issue_pass(for visitor : String, *, days : Int32 = 1)
#                  ^ label: internal
#                                       ^ label: length
  visitor * days
# ^ label: use
# ^ definition: internal
# ^ references: internal, use
# ^ rename: guest -> internal, use
  #         ^ label: factor
  #         ^ references.includes: length, factor
end

ticket = issue_pass(for: "Ada", days: 2)
#                   ^ signatureHelp.includes: for
#                               ^ definition: length
#                               ^ signatureHelp.includes: days
#                                     ^ signatureHelp.activeParameter: days
p ticket
# ^ hover.type: String
