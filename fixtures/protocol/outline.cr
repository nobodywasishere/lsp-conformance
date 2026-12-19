class OutlineLedger
#     ^ label: ledger
#     ^ documentSymbol.includes: OutlineLedger, balance
#     ^ workspaceSymbol: OutlineLedger
#     ^ semanticTokens: class
#     ^ prepareTypeHierarchy: OutlineLedger
  def balance : Int32
  #   ^ label: balance
  #   ^ prepareCallHierarchy: balance
    42
  end
end

ledger = OutlineLedger.new
puts ledger.balance
#    ^ typeDefinition: ledger
#           ^ declaration: balance
#           ^ definition: balance
