class ManagedTicket
#     ^ label: ticket
  @@created = 0
  getter serial : Int32

  def initialize
    @@created += 1
    @serial = @@created
  end

  def self.created
  #        ^ label: counter
    @@created
  end

  def finalize
  end
end

ticket = ManagedTicket.new
#        ^ definition: ticket
p ticket
# ^ hover.type: ManagedTicket
serial = ticket.serial
p serial
# ^ hover.type: Int32
total = ManagedTicket.created
#                     ^ definition: counter
p total
# ^ hover.type: Int32
allocated = typeof(ManagedTicket.allocate)
p allocated
# ^ hover.type: ManagedTicket.class
