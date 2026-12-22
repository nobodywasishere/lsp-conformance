require "spec"
require "../src/receipts"

describe Receipt do
#        ^ definition: receipt
  it "has a serial number" do
  #         ^ label: description
    slip = Receipt.new
    #      ^ definition: receipt
    number = slip.serial
    #        ^ typeDefinition: receipt
    #             ^ label: exercised
    #             ^ definition: serial
    #             ^ references: serial, dormant, exercised
    #             ^ rename: identifier -> serial, dormant, exercised
    p number
    # ^ hover.type: Int32
    number.should eq(32)
  end
end
