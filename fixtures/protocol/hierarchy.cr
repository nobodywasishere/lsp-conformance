class AuditParent
#     ^ subtypes: AuditChild
end

class AuditChild < AuditParent
#     ^ supertypes: AuditParent
#     ^ semanticTokensRange: class
#     ^ semanticTokensDelta: class
end

def audit_leaf
#   ^ incomingCalls: audit_root
  42
end

def audit_root
#   ^ outgoingCalls: audit_leaf
  audit_leaf
end

puts audit_root
