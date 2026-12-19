require "./client"

class Freshness
  getter location : String
  getter first_status : String
  getter first_ms : Float64?
  getter correct_ms : Float64?
  getter attempts = 0

  def initialize(@location : String, @first_status : String = "timeout") : Nil
  end

  # Both timings start at didChange. A retry's elapsed time includes every
  # earlier response and the pauses between requests.
  def measure(start : Time::Instant, limit : Time::Span, interval : Time::Span,
              & : Time::Span -> Tuple(String, Time::Instant)) : Nil
    deadline = start + limit

    loop do
      remaining = deadline - Time.instant

      if remaining <= Time::Span.zero
        break
      end

      @attempts += 1
      status, received = yield remaining

      if received > deadline
        break
      end

      elapsed = (received - start).total_milliseconds

      if @attempts == 1
        @first_status = status
        @first_ms = elapsed
      end

      if status == "pass"
        @correct_ms = elapsed
        break
      end

      if Time.instant + interval >= deadline
        break
      end

      sleep interval
    end
  rescue Client::RequestTimeout
    # No response within the remaining budget. Keep any earlier observation.
  end
end
