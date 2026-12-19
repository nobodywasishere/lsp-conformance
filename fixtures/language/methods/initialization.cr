class PendingMessage
  @note : String?
  @weight = 0_u16

  def initialize(id : Int32)
    if id.positive?
      @note = id.to_s
    end
  end

  def summary
    note = @note
    p note
    # ^ hover.type: String?
    if note
      p note
      # ^ hover.type: String
    end

    @weight
  end
end

weight = PendingMessage.new(ARGV.size).summary
p weight
# ^ hover.type: UInt16

module ScopedDefaults
  private DEFAULT_LIMIT = 8_u8

  def self.limit
    DEFAULT_LIMIT
  end
end

limit = ScopedDefaults.limit
p limit
# ^ hover.type: UInt8
