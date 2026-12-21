require "./ledger/accounts"

account = LedgerAccount.new
#         ^ definition: account
currency = account.currency
# @0 definition: accessor
# @0 completion.includes: currency
label = currency.unit
#       ^ typeDefinition: currency
#                ^ definition: unit
#                ^ completion.includes: unit
p label
# ^ hover.type: String
