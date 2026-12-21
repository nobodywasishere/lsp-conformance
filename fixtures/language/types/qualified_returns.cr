module LocalPacket
  class Header
  #     ^ label: local
  end

  def self.header : Header
  #                 ^ definition: local
  #                 ^ definition.excludes: remote
    Header.new
  # ^ definition: local
  end
end

module RemotePacket
  class Header
  #     ^ label: remote
  end

  def self.header : Header
  #                 ^ definition: remote
  #                 ^ definition.excludes: local
    Header.new
  # ^ definition: remote
  end
end

left = LocalPacket.header
right = RemotePacket.header
p left
# ^ hover.type: LocalPacket::Header
# ^ typeDefinition: local
p right
# ^ hover.type: RemotePacket::Header
# ^ typeDefinition: remote
