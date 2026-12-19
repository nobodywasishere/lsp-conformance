require "./amount"

total : Int32 = invoice_amount
#               ^ workspaceDiagnostic: error
#               ^ after.workspaceDiagnostic.noErrors: true
puts total
