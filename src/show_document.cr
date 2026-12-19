require "./editor_buffers"
require "./wire_model"

# A headless editor over trusted snapshots. A server URI can only select
# an existing entry; it is never passed to a file, network or OS operation.
class ShowDocument
  METHOD = "window/showDocument"
  FILE   = "Shelf 💎.cr"
  alias Point = Tuple(Int32, Int32)

  getter buffers = EditorBuffers.new
  getter visible : String?
  getter focused : String?
  getter selection : Tuple(Point, Point)?
  getter status = "unobserved"

  def initialize(@model : WireModel) : Nil
  end

  def remember(path : String, text : String) : Nil
    buffers.remember(path, text)
  end

  def receive(message : JSON::Any, &) : Nil
    id = message["id"]?
    unless id
      @status = "wrong"
      return
    end
    unless WireModel.request_id?(id) && message["jsonrpc"]? == "2.0"
      @status = "wrong"
      yield({jsonrpc: "2.0", id: WireModel.request_id?(id) ? id : nil, error: {code: -32600, message: "Invalid request"}})
      return
    end

    params = message["params"]? || JSON::Any.new(nil)
    success = show(params)
    if success.nil?
      @status = "wrong"
      yield({jsonrpc: "2.0", id: id, error: {code: -32602, message: "Invalid showDocument parameters"}})
      return
    end

    if @status == "unobserved" || (@status == "refused" && success)
      @status = success ? "pass" : "refused"
    end
    yield({jsonrpc: "2.0", id: id, result: {success: success}})
  end

  private def show(params)
    unless @model.valid?(METHOD, "params", params)
      return
    end
    uri = EditorBuffers.parse_uri(params["uri"].as_s) || return
    range = params["selection"]?
    if range && point(range["start"]) > point(range["end"])
      return
    end
    if params["external"]? == true
      return false
    end
    path = EditorBuffers.local_path(uri) || return false
    snapshot = buffers[path] || return false
    if range
      lines = snapshot[:text].split(/\r\n|\n|\r/)
      left = position(lines, range["start"]) || return false
      right = position(lines, range["end"]) || return false
      selection = {left, right}
    end

    @visible = path
    @selection = selection
    if params["takeFocus"]? == true
      @focused = path
    end
    true
  end

  private def point(value)
    {value["line"].as_i, value["character"].as_i}
  end

  private def position(lines, value)
    line, column = point(value)
    text = lines[line]? || return
    units = text.to_utf16
    column = Math.min(units.size, column)
    if column < units.size && units[column].in?(0xdc00..0xdfff)
      return
    end
    {line, column}
  end
end
