ROOT_TITLE = "outside"
# @0 label: outer

module ClientConfig
  ROOT_TITLE = 123
# ^ label: inner

  def self.title
    ::ROOT_TITLE
    # ^ definition: outer
  end

  def self.code
    ROOT_TITLE
  # ^ definition: inner
  end
end

outside = ClientConfig.title
p outside
# ^ hover.type: String
inside = ClientConfig.code
p inside
# ^ hover.type: Int32
