macro bundle_values(value)
#     ^ label: one
  {{value}}
end

macro bundle_values(first, second, *rest)
#     ^ label: many
  { {{first}}, {{second}}, {{rest.splat}} }
end

single = bundle_values('a')
#        ^ definition: one
p single
# ^ hover.type: Char

packed = bundle_values("Ada", 3, true)
#        ^ definition: many
#                      ^ edit: 6_u16)
p packed
# ^ hover.type: Tuple(String, Int32, Bool)
# ^ after.hover.type: UInt16
