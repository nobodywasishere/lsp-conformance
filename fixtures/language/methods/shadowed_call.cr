def request_code
#   ^ label: method
#   ^ incomingCalls: inspect_code
  "accepted"
end

def inspect_code
#   ^ outgoingCalls: request_code
  request_code = 202
# ^ label: local
  number = request_code
  #        ^ label: read
  #        ^ definition: local
  #        ^ references: local, read
  #        ^ rename: status -> local, read
  #        ^ documentHighlight: local, read
  #        ^ prepareRename: read
  #        ^ semanticTokens: variable
  message = request_code()
  #         ^ label: call
  #         ^ definition: method
  #         ^ references: method, call
  #         ^ rename: response_code -> method, call
  #         ^ moniker.same: method
  #         ^ prepareCallHierarchy: request_code
  p number
  # ^ hover.type: Int32
  p message
  # ^ hover.type: String
end

inspect_code
