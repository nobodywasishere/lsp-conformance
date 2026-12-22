class AccountBalance
  def balance
  #   ^ label: amount
  #   ^ documentHighlight: amount, reading
  #   ^ after.documentHighlight: amount
    42
  end
end

class LedgerBalance
  def balance
  #   ^ label: other_amount
    90
  end
end

ledger = AccountBalance.new
#        ^ edit: LedgerBalance.new
p ledger.balance
#        ^ label: reading
#        ^ definition: amount
