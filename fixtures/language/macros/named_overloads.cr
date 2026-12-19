macro extract_key(*, id)
#     ^ label: numeric
#     ^ documentSymbol.includes: extract_key
  {{id}}.to_i
end

macro extract_key(*, name)
#     ^ label: named
  {{name}}.to_s
end

identifier = extract_key(id: "7")
#            ^ definition: numeric
#            ^ semanticTokensRange: macro
#                        ^ signatureHelp.includes: id
caption = extract_key(name: "Ada")
#         ^ definition: named
#                     ^ edit: id: "7")
p identifier
# ^ hover.type: Int32
p caption
# ^ hover.type: String
# ^ after.hover.type: Int32
