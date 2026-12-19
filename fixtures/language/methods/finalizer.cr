class LeaseHandle
  def initialize(@token : UInt64)
  #              ^ label: field
  end

  def finalize
  #   ^ prepareCallHierarchy: finalize
  #   ^ documentSymbol.includes: LeaseHandle, finalize
  #   ^ outgoingCalls: release_token
    release_token(@token)
  # ^ definition: release
    #             ^ definition: field
  end

  private def release_token(token : UInt64)
  #           ^ label: release
  #           ^ incomingCalls: finalize
    token
  end
end

lease = LeaseHandle.new(3_u64)
p lease
# ^ hover.type: LeaseHandle
