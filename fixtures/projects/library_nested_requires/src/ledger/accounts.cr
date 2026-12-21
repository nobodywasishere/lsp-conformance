require "./models/currency"

class LedgerAccount
#     ^ label: account
  def currency
  #   ^ label: accessor
    LedgerCurrency.new
  # ^ definition: currency
  end
end
