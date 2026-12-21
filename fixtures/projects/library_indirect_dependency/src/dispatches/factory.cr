require "./ticket"

module DispatchFactory
  def self.build
  #        ^ label: factory
    DispatchTicket.new
  # ^ definition: ticket
  end
end
