theme = "light"
# @0 label: binding
sheet = <<-STYLE
#          ^ label: open
#          ^ linkedEditingRange: open, close
  .#{theme} { color: #abc8; }
  #  ^ label: use
  #  ^ definition: binding
  #  ^ references: binding, use
  #  ^ rename: variant -> binding, use
  #                  ^ documentColor: #aabbcc88
  #                  ^ colorPresentation: #22446688
  STYLE
# ^ label: close
# ^ linkedEditingRange: open, close
p sheet
# ^ hover.type: String
