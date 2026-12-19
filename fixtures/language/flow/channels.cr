queue = Channel(Int32).new(1)
spawn do
  queue.send(42)
end

message = select
          when received = queue.receive
            p received
            # ^ hover.type: Int32
            received.to_s
          when timeout(1.second)
            "timeout"
          end
p message
# ^ hover.type: String
p queue
# ^ hover.type: Channel(Int32)
