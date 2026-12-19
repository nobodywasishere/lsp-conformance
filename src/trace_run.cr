require "./wire_model"

# Trace payloads may contain source code. Store only the outcome for each
# phase, and never interpret the server's choice of message or language.
class TraceRun
  SET    = "$/setTrace"
  LOG    = "$/logTrace"
  PHASES = {
    "initial"   => "off",
    "messages"  => "messages",
    "verbose"   => "verbose",
    "downgrade" => "messages",
    "disabled"  => "off",
  }

  @phase = "initial"
  @transition = false
  @observed = Set(String).new
  @invalid = Set(String).new

  def initialize(@model : WireModel) : Nil
  end

  def receive(params : JSON::Any, request : Bool) : Nil
    if request || !@model.valid?(LOG, "params", params)
      @invalid << @phase
      return
    end

    # A server may trace the incoming setTrace itself at the old level.
    if @transition
      return
    end

    level = PHASES[@phase]
    if level == "off" || (level == "messages" && params.as_h.has_key?("verbose"))
      @invalid << @phase
    else
      @observed << @phase
    end
  end

  def exercise(client : Client, caps : JSON::Any, budget : Time::Span) : Nil
    symbols = Protocol.supported?(caps, "workspaceSymbol")
    PHASES.each do |phase, level|
      if phase == "initial"
        next
      end

      @phase = phase
      @transition = phase.in?("downgrade", "disabled")
      client.notify(SET, {value: level})
      if @transition
        client.dispatch_pending(20.milliseconds)
        @transition = false
      end

      if symbols
        probe(client, budget)
      elsif phase.in?("downgrade", "disabled")
        # Repeat at the now stable level when no read-only probe is available.
        client.notify(SET, {value: level})
      end
      client.dispatch_pending(25.milliseconds)
    end
  end

  private def probe(client, budget)
    client.request("workspace/symbol", {query: "OrchardInventory"}, budget)
  rescue Client::ResponseError | Client::RequestTimeout
    # The request supplies traffic. Its result is unrelated to trace quality.
  end

  def summarize(results : Hash(String, String)) : Nil
    PHASES.each_key do |phase|
      results["#{LOG} (#{phase})"] = status(phase)
    end
    results[LOG] = if !@invalid.empty?
                     "wrong"
                   elsif @observed.empty?
                     "unobserved"
                   else
                     "pass"
                   end
    results[SET] = if @invalid.any? { |phase| phase != "initial" }
                     "wrong"
                   elsif %w[messages verbose downgrade].all? { |phase| @observed.includes?(phase) }
                     "pass"
                   else
                     "unobserved"
                   end
  end

  private def status(phase)
    if @invalid.includes?(phase)
      "wrong"
    elsif @observed.includes?(phase) || (PHASES[phase] == "off" && !@observed.empty?)
      "pass"
    else
      "unobserved"
    end
  end
end
