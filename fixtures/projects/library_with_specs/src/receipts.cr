class Receipt
#     ^ label: receipt
  def serial
  #   ^ label: serial
    32
  end
end

def unused_receipt
  Receipt.new.serial
  #           ^ label: dormant
  #           ^ definition: serial
end
