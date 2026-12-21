require "./ledger/accounts"

account = LedgerAccount.new
#         ^ definition: account
currency = account.currency
#                  ^ definition: accessor
#                  ^ completion.includes: currency
label = currency.unit
#       ^ typeDefinition: currency
#                ^ definition: unit
#                ^ completion.includes: unit
p label
# ^ hover.type: String
