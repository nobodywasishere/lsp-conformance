require "./wire_model"

# Server-created tokens are independent of request IDs and partial results.
# Each token names one operation, even after the operation has ended.
class WorkProgress
  CREATE = "window/workDoneProgress/create"
  CANCEL = "window/workDoneProgress/cancel"
  TYPES  = {
    "begin"  => "WorkDoneProgressBegin",
    "report" => "WorkDoneProgressReport",
    "end"    => "WorkDoneProgressEnd",
  }

  @created = Set(JSON::Any).new
  @started = Set(JSON::Any).new
  @ended = Set(JSON::Any).new
  @cancelled = Set(JSON::Any).new
  @invalid = Set(JSON::Any).new
  @rejected = false

  def initialize(@model : WireModel) : Nil
  end

  def create(params : JSON::Any) : Bool
    unless @model.valid?(CREATE, "params", params)
      @rejected = true
      return false
    end

    token = params["token"]
    if @created.includes?(token) || @invalid.includes?(token)
      @invalid << token
      return false
    end

    @created << token
    true
  end

  # Return a token only at the point where the client should send cancel.
  def receive(params : JSON::Any, *, cancel : Bool = true) : JSON::Any?
    fields = params.as_h? || return
    token = fields["token"]? || JSON::Any.new(nil)
    value = fields["value"]? || JSON::Any.new(nil)
    kind = value.as_h?.try(&.["kind"]?).try(&.as_s?) || ""
    unless @created.includes?(token) || TYPES.has_key?(kind)
      return
    end

    unless valid_event?(token, kind, value)
      @invalid << token
      return
    end

    case kind
    when "begin"
      @started << token
      if cancel && value["cancellable"]? == true
        @cancelled << token
        return token
      end
    when "end"
      @ended << token
    end
    nil
  end

  private def valid_event?(token, kind, value)
    type = TYPES[kind]? || return false
    unless @model.valid_type?("ProgressToken", token)
      return false
    end
    if !@created.includes?(token) || @ended.includes?(token) || @invalid.includes?(token)
      return false
    end
    if @started.includes?(token) == (kind == "begin")
      return false
    end
    unless @model.valid_type?(type, value)
      return false
    end
    kind == "end" || (value["percentage"]?.try(&.as_i) || 0) <= 100
  end

  def pending? : Bool
    @created.any? { |token| !@ended.includes?(token) && !@invalid.includes?(token) }
  end

  def summarize(results : Hash(String, String)) : Nil
    results[CREATE] = if @rejected || !@invalid.empty?
                        "wrong"
                      elsif @created.empty? || pending?
                        "unobserved"
                      else
                        "pass"
                      end
    results[CANCEL] = if @cancelled.any? { |token| @invalid.includes?(token) }
                        "wrong"
                      elsif @cancelled.empty? || !@cancelled.subset_of?(@ended)
                        "unobserved"
                      else
                        "ended"
                      end
  end
end
