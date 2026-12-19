class ResultCell(T)
#     ^ label: cell
#     ^ workspaceSymbol.location: ResultCell -> cell
#     ^ documentSymbol.includes: ResultCell, unwrap
#     ^ foldingRange: finish
  def initialize(@value : T)
  end

  # Returns the original payload.
  def unwrap : T
  #   ^ label: accessor
    @value
  end
end
# @0 label: finish

initial = 9
#         ^ edit: false
integer = ResultCell.new(initial).unwrap
#                                 ^ label: numeric
#                                 ^ declaration: accessor
#                                 ^ definition: accessor
#                                 ^ hover.documentation: original payload
#                                 ^ references: accessor, numeric, textual
#                                 ^ rename: payload -> accessor, numeric, textual
word = ResultCell.new("nine").unwrap
#                             ^ label: textual
#                             ^ definition: accessor
#                             ^ moniker.same: numeric
#                             ^ completion.documentation: unwrap -> original payload
p integer
# ^ hover.type: Int32
# ^ after.hover.type: Bool
p word
# ^ hover.type: String
# ^ selectionRange: word_use
# ^ label: word_use
