require "./editor_buffers"
require "./text_edits"
require "./wire_model"

class ApplyEdit
  METHOD = "workspace/applyEdit"
  getter status = "unobserved"

  def initialize(@model : WireModel, @buffers : EditorBuffers) : Nil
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
    unless @model.valid?(METHOD, "params", params)
      @status = "wrong"
      yield({jsonrpc: "2.0", id: id, error: {code: -32602, message: "Invalid workspace edit"}})
      return
    end

    yield({jsonrpc: "2.0", id: id, result: apply(params["edit"])})
  end

  private def apply(edit)
    pending = {} of String => EditorBuffers::Snapshot
    annotations = edit["changeAnnotations"]?.try(&.as_h) || {} of String => JSON::Any
    # LSP prefers documentChanges when both representations are present.
    if changes = edit["documentChanges"]?
      changes.as_a.each_with_index do |change, index|
        if change["kind"]?
          return failure("refused", "Resource operations are disabled", index)
        end
        doc = change["textDocument"]
        if error = stage(pending, doc["uri"].as_s, doc["version"].as_i?, change["edits"], annotations, ordered: true)
          return failure(error[0], error[1], index)
        end
      end
    elsif changes = edit["changes"]?
      changes.as_h.each do |uri, edits|
        if error = stage(pending, uri, nil, edits, annotations)
          return failure(error[0], error[1], nil)
        end
      end
    end

    @buffers.commit(pending)
    if !pending.empty? && @status.in?("unobserved", "refused")
      @status = "pass"
    end
    JSON.parse(%({"applied":true}))
  end

  private def stage(pending, value, version, edits, annotations, *, ordered = false)
    uri = EditorBuffers.parse_uri(value) || return {"wrong", "Invalid document URI"}
    path = EditorBuffers.local_path(uri)
    unless path && (snapshot = @buffers[path])
      return {"refused", "Document is outside the editable fixture set"}
    end
    if prior = pending[path]?
      unless ordered
        return {"wrong", "Ambiguous URI aliases in changes"}
      end
      snapshot = prior
    end
    if version && version != snapshot[:version]
      return {"stale", "Document version mismatch"}
    end
    if error = check_edits(edits.as_a, annotations)
      return error
    end

    original = snapshot[:text]
    text = TextEdits.apply(original, edits.as_a, clamp: true)
    unless text
      return {"wrong", "Invalid or overlapping text ranges"}
    end
    text = text.gsub(/\r\n?/, "\n")
    if text != original
      pending[path] = {text: text, version: snapshot[:version] + 1}
    end
    nil
  end

  private def check_edits(edits, annotations)
    edits.each do |edit|
      if edit["snippet"]?
        return {"refused", "Snippet edits are disabled"}
      end
      range = edit["range"]
      left, right = range["start"], range["end"]
      if {left["line"].as_i, left["character"].as_i} > {right["line"].as_i, right["character"].as_i}
        return {"wrong", "Reversed text range"}
      end
      if id = edit["annotationId"]?
        details = id.as_s?.try { |key| annotations[key]? }
        unless details
          return {"wrong", "Unknown change annotation"}
        end
        if details["needsConfirmation"]? == true
          return {"refused", "Confirmation required"}
        end
      end
    end
    nil
  end

  private def failure(outcome, reason, index)
    if @status != "wrong" && (outcome != "refused" || @status == "unobserved")
      @status = outcome
    end
    result = JSON.parse({applied: false, failureReason: reason}.to_json)
    if index
      result.as_h["failedChange"] = JSON::Any.new(index.to_i64)
    end
    result
  end
end
