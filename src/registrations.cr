require "./wire_model"
require "uri"

# Only advertise dynamic features the lifecycle client can actually drive.
class Registrations
  REGISTER   = "client/registerCapability"
  UNREGISTER = "client/unregisterCapability"
  NOTEBOOK   = "notebookDocument/sync"
  FILES      = %w[willCreate didCreate willRename didRename willDelete didDelete]

  getter accepted = Hash(String, Int32).new(0)
  getter rejected = Hash(String, Int32).new(0)
  getter model = WireModel.new
  property capabilities = JSON.parse("{}")
  @entries = {} of String => JSON::Any

  def initialize(@root : String) : Nil
  end

  # A batch either succeeds in full or leaves the previous state intact.
  def update(method : String, params : JSON::Any) : Bool
    register = method == REGISTER
    key = register ? "registrations" : "unregisterations"
    entries = @entries.dup
    params[key].as_a.each do |item|
      id = item["id"].as_s
      feature = item["method"].as_s
      if register
        if entries.has_key?(id) || !allowed?(feature, item["registerOptions"])
          return reject(method)
        end

        entries[id] = item
      elsif entries[id]?.try(&.["method"]) == feature
        entries.delete(id)
      else
        return reject(method)
      end
    end

    @entries = entries
    accepted[method] += 1
    true
  rescue KeyError | TypeCastError
    reject(method)
  end

  private def reject(method)
    rejected[method] += 1
    false
  end

  private def allowed?(method, options)
    if method == NOTEBOOK
      model.valid_type?("NotebookDocumentSyncOptions", options)
    elsif FILES.any? { |name| method == "workspace/#{name}Files" }
      model.valid_type?("FileOperationRegistrationOptions", options)
    else
      false
    end
  end

  private def options(method, static)
    providers = @entries.values.compact_map do |entry|
      if entry["method"] == method
        entry["registerOptions"]
      end
    end

    if static && allowed?(method, static)
      providers << static
    end

    providers
  end

  def file?(name : String, path : String) : Bool
    static = capabilities.dig?("workspace", "fileOperations", name)
    options("workspace/#{name}Files", static).any? do |provider|
      provider["filters"].as_a.any? do |filter|
        scheme = filter["scheme"]?
        pattern = filter["pattern"]
        insensitive = pattern.dig?("options", "ignoreCase") == true
        (!scheme || scheme == "file") && pattern["matches"]? != "folder" &&
          matches?(pattern["glob"].as_s, path, insensitive)
      end
    end
  end

  def notebook?(path : String, type : String, save : Bool = false) : Bool
    options(NOTEBOOK, capabilities["notebookDocumentSync"]?).any? do |provider|
      if save && provider["save"]? != true
        next false
      end

      provider["notebookSelector"].as_a.any? do |selector|
        cells = selector["cells"]?.try(&.as_a?)
        (!cells || cells.any? { |cell| cell["language"] == "crystal" }) &&
          notebook_filter?(selector["notebook"]?, path, type)
      end
    end
  end

  private def notebook_filter?(filter, path, type)
    unless filter
      return true
    end

    if name = filter.as_s?
      return name == type || name == "*"
    end

    if filter["scheme"]? && filter["scheme"] != "file"
      return false
    end

    if name = filter["notebookType"]?
      unless name == type || name == "*"
        return false
      end
    end

    pattern = filter["pattern"]? || return true
    notebook_pattern?(pattern, path)
  end

  private def notebook_pattern?(pattern, path)
    if glob = pattern.as_s?
      return matches?(glob, path)
    end

    base = pattern["baseUri"]
    uri = URI.parse(base.as_s? || base["uri"].as_s)
    prefix = URI.decode(uri.path).rchop('/') + "/"
    uri.scheme == "file" && path.starts_with?(prefix) && File.match?(pattern["pattern"].as_s, path.lchop(prefix))
  end

  private def matches?(pattern, path, insensitive = false)
    relative = path.lchop(@root + "/")
    if insensitive
      pattern = pattern.downcase
      path = path.downcase
      relative = relative.downcase
    end

    File.match?(pattern, path) || File.match?(pattern, relative)
  end
end
