def stock_label
#   ^ label: global_method
  "warehouse"
end

macro stock_unit
  1_u16
end

module LocalStock
  def self.stock_label
  #        ^ label: local_method
    :shelf
  end

  macro stock_unit
    false
  end

  def self.inspect_scope
    nearby = stock_label
    #        ^ definition: local_method
    p nearby
    # ^ hover.type: Symbol

    distant = ::stock_label
    #           ^ definition: global_method
    p distant
    # ^ hover.type: String

    local_unit = stock_unit
    p local_unit
    # ^ hover.type: Bool

    global_unit = ::stock_unit
    p global_unit
    # ^ hover.type: UInt16
  end
end

LocalStock.inspect_scope
