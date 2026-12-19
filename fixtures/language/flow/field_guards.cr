class OptionalCaption
  def initialize(@caption : String?)
  #              ^ label: field
  end

  def clear
    @caption = nil
  # ^ label: reset
  end

  def preview
    saved = @caption
    #       ^ label: read
    #       ^ definition: field
    #       ^ references: field, reset, read, reread
    if saved
      clear
      p saved
      # ^ hover.type: String
      width = saved.size
      #             ^ completion.includes: size, upcase
      p width
      # ^ hover.type: Int32
      current = @caption
      #         ^ label: reread
      #         ^ definition: field
      p current
      # ^ hover.type: String?
    end
  end
end

OptionalCaption.new(ARGV.first?).preview
