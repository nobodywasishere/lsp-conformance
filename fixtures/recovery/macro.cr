def choose_pending
  false
end

def choose_ready
  true
end

def choose_state; choose_pending; end
#   ^ outgoingCalls: choose_pending
#   ^ after.outgoingCalls: choose_ready
#                 ^ edit: choose_ready; end; {% if true %}
