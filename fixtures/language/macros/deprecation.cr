@[Deprecated("Use current_label")]
def legacy_label
#   ^ label: legacy
  "old"
end

def current_label
  "new"
end

title = legacy_label
#       ^ definition: legacy
#       ^ diagnostic: warning
#       ^ hover.includes: current_label
p title
# ^ hover.type: String
