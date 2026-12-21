class LazyScanner
#     ^ label: scanner
  def read : String
  #   ^ label: read
    "ready"
  end
end

class ScannerOwner
  @scanner : LazyScanner?
  #          ^ definition: scanner

  def scanner
  #   ^ label: accessor
    @scanner ||= LazyScanner.new
    #            ^ definition: scanner
  end

  def reset
    @scanner = nil
  end
end

owner = ScannerOwner.new
initial = owner.scanner
#               ^ definition: accessor
#               ^ completion.includes: scanner, reset
p initial
# ^ hover.type: LazyScanner
# ^ typeDefinition: scanner
owner.reset
again = owner.scanner
#             ^ definition: accessor
state = again.read
#             ^ definition: read
#             ^ completion.includes: read
p state
# ^ hover.type: String
