require "spec"
require "../src/catalog"
#               ^ documentLink: module

def lookup_label
#   ^ outgoingCalls: fetch_data
  TypedCatalog::Entry.new("Ada").fetch_data
# ^ definition: module
  #             ^ definition: entry
  #                              ^ label: call
  #                              ^ definition: read
  #                              ^ moniker.same: read
  #                              ^ references: read, call
  #                              ^ rename: read_data -> read, call
end

describe TypedCatalog::Entry do
# @0 codeLens: actionable
  it "preserves the entry type" do
# ^ codeLens: actionable
    lookup_label.should eq("Ada")
  end
end
