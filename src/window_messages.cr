require "./wire_model"

# Keep only evidence of the exchange. Message text and telemetry may
# contain private workspace data and must not appear in the report.
class WindowMessages
  LOG       = "window/logMessage"
  SHOW      = "window/showMessage"
  REQUEST   = "window/showMessageRequest"
  TELEMETRY = "telemetry/event"
  METHODS   = [LOG, SHOW, REQUEST, TELEMETRY]

  @results = {} of String => String
  # Live clients dismiss all prompts. Tests may simulate a user selection.
  property action_index : Int32?

  def initialize(@model : WireModel) : Nil
  end

  def receive(message : JSON::Any, &) : Nil
    method = message["method"].as_s
    id = message["id"]?
    params = message["params"]?
    valid = valid_envelope?(message, method, id)
    payload = !!params && @model.valid?(method, "params", params)
    if valid && payload
      @results[method] ||= "pass"
    else
      @results[method] = "wrong"
    end

    unless id
      return
    end

    unless valid
      yield({jsonrpc: "2.0", id: WireModel.request_id?(id) ? id : nil, error: {code: -32600, message: "Invalid request"}})
      return
    end

    if params && payload
      yield({jsonrpc: "2.0", id: id, result: selection(params)})
    else
      yield({jsonrpc: "2.0", id: id, error: {code: -32602, message: "Invalid message parameters"}})
    end
  end

  private def valid_envelope?(message, method, id)
    unless message["jsonrpc"]? == "2.0"
      return false
    end

    if method == REQUEST
      !!id && WireModel.request_id?(id)
    else
      id.nil?
    end
  end

  private def selection(params)
    index = action_index
    if index && index >= 0
      params["actions"]?.try(&.as_a[index]?)
    end
  end

  def summarize(results : Hash(String, String)) : Nil
    METHODS.each { |method| results[method] = @results.fetch(method, "unobserved") }
  end
end
