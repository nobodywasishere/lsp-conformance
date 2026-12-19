class FareGuide
  # Returns the ticket fare in cents.
  def fare
  #   ^ label: original
    100
  end

  # :ditto:
  def fare_for(zone : Int32)
  #   ^ label: copied
    fare * zone
  end

  # :nodoc:
  def audit
    true
  end
end

class WeekendGuide < FareGuide
  # :inherit:
  def fare
  #   ^ label: override
    super // 2
  # ^ definition: original
  end
end

guide = FareGuide.new
p guide.fare_for(2)
#       ^ definition: copied
#       ^ hover.documentation: ticket fare in cents
#       ^ completion.documentation: fare_for -> ticket fare in cents
p guide.audit
#       ^ hover.excludes: :nodoc:
p WeekendGuide.new.fare
#                  ^ definition: override
#                  ^ hover.documentation: ticket fare in cents
