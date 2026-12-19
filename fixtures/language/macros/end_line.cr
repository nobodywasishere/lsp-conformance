def span_end(value, last = __END_LINE__)
#   ^ label: span
  last
end

last_line = span_end(
#           ^ definition: span
  "a multiline call"
# ^ signatureHelp.includes: last
)
p last_line
# ^ hover.type: Int32
