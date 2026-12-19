require "spec"

quantity = 123
#       ^ inlayHint.includes: Int32
#           ^ semanticTokens: number
limit : Int32 = 10
# @0 diagnostic.noErrors: true

describe "Inventory" do
  it "counts items" do
    # @0 codeLens: actionable
    limit.should be > 0
    quantity.to_s.should_not be_empty
  end
end
