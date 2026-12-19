class BaseRecord
  def identifier : Int32
  #   ^ label: base
    42
  end
end

class DerivedRecord < BaseRecord
end

DerivedRecord.new.identifier
#                 ^ definition: base
