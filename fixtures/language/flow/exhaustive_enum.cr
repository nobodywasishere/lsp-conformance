enum DispatchState
#    ^ label: enum
#    ^ documentSymbol.includes: DispatchState, Waiting, Sent
#    ^ semanticTokens: enum
  Waiting
# ^ label: waiting
# ^ semanticTokensRange: enumMember
  Sent
# ^ label: sent
end

def next_step(state : DispatchState)
#                     ^ definition: enum
  case state
  in .waiting? then :dispatch
  in .sent?    then "done"
  end
end

status = ARGV.empty? ? DispatchState::Waiting : DispatchState::Sent
#                                     ^ definition: waiting
#                                     ^ completion.includes: Waiting, Sent
#                                                              ^ definition: sent
step = next_step(status)
#                ^ typeDefinition: enum
p step
# ^ hover.type: Symbol | String
