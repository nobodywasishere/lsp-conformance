require "./dispatches/service"

service = DispatchService.new
#         ^ definition: service
ticket = service.issue
#                ^ definition: issue
#                ^ completion.includes: issue
code = ticket.code
#      ^ typeDefinition: ticket
#             ^ definition: code
#             ^ completion.includes: code
p code
# ^ hover.type: Int32
# ^ after.hover.type: Bool
