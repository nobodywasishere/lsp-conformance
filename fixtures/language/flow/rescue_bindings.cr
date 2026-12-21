def sample_attempt(& : -> Int32)
  begin
    answer = yield
  # ^ label: assigned
  rescue ArgumentError
    p answer
    # ^ label: caught
    # ^ definition: assigned
    # ^ references: assigned, caught, cleanup
    # ^ documentHighlight: assigned, caught, cleanup
    # ^ rename: response -> assigned, caught, cleanup
    # ^ hover.type: Int32?
    0
  ensure
    p answer
    # ^ label: cleanup
    # ^ definition: assigned
    # ^ hover.type: Int32?
  end
end

reading = sample_attempt { ARGV.first.to_i }
p reading
# ^ hover.type: Int32
