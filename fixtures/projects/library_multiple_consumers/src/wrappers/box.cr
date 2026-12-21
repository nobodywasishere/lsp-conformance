class DataWrapper(T)
#     ^ label: wrapper
  def initialize(@data : T)
  end

  def unwrap
  #   ^ label: unwrap
    @data
  end
end
