def save_text
#   ^ incomingCalls: persist_item
  "saved"
end

def save_bytes
  Bytes.empty
end

def persist_item
#   ^ prepareCallHierarchy: persist_item
#   ^ outgoingCalls: save_text
#   ^ after.outgoingCalls: save_bytes
  save_text
# ^ edit: save_bytes
end

persist_item
