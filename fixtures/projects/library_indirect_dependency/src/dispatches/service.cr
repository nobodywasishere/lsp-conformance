require "./factory"

class DispatchService
#     ^ label: service
  def issue
  #   ^ label: issue
    DispatchFactory.build
    #               ^ definition: factory
  end
end
