require "spec"

quantity = "x"
#       ^ inlayHint.includes: String
#           ^ semanticTokens: string
limit : Int32 = "ten"
# @0 diagnostic: error

describe "Inventory" do
  # Count items supplied as text.
  it "counts items" do
    # @0 codeLens: actionable
    limit.should be > 0
    quantity.to_s.should_not be_empty
  end
end
