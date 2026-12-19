require "./wire_model"
require "./workspace_settings"
require "./work_progress"
require "./trace_run"
require "./window_messages"
require "./show_document"
require "./apply_edit"
require "uri"

# Only advertise dynamic features the lifecycle client can actually drive.
class Registrations
  REGISTER   = "client/registerCapability"
  UNREGISTER = "client/unregisterCapability"
  NOTEBOOK   = "notebookDocument/sync"
  WATCH      = "workspace/didChangeWatchedFiles"
  FOLDERS    = "workspace/didChangeWorkspaceFolders"
  CONTENT    = "workspace/textDocumentContent"
  CONFIGURE  = "workspace/didChangeConfiguration"
  FILES      = %w[willCreate didCreate willRename didRename willDelete didDelete]

  getter accepted = Hash(String, Int32).new(0)
  getter rejected = Hash(String, Int32).new(0)
  getter model = WireModel.new
  getter capabilities = JSON.parse("{}")
  getter settings : WorkspaceSettings
  getter progress : WorkProgress
  getter trace : TraceRun
  getter messages : WindowMessages
  getter display : ShowDocument
  getter edits : ApplyEdit
  @entries = {} of String => JSON::Any

  def initialize(@root : String) : Nil
    @settings = WorkspaceSettings.new(@root)
    @progress = WorkProgress.new(model)
    @trace = TraceRun.new(model)
    @messages = WindowMessages.new(model)
    @display = ShowDocument.new(model)
    @edits = ApplyEdit.new(model, @display.buffers)
  end

  def configuration?(explicit : Bool = false) : Bool
    @entries.values.any? do |entry|
      unless entry["method"] == CONFIGURE
        next false
      end

      section = entry["registerOptions"]?.try(&.as_h?).try(&.["section"]?)
      unless section
        next !explicit
      end
      (section.as_a? || [section]).any? do |name|
        name.in?("crystalFixture", WorkspaceSettings::SECTION) || (!explicit && name == "")
      end
    end
  end

  def capabilities=(caps : JSON::Any) : Nil
    @capabilities = caps
    content = caps.dig?("workspace", "textDocumentContent")
    if id = content.try(&.as_h?).try(&.["id"]?).try(&.as_s?)
      if content && allowed?(CONTENT, content)
        @entries[id] = JSON.parse({id: id, method: CONTENT, registerOptions: content}.to_json)
      end
    end
    # A string here is a registration ID the server may later revoke.
    options = caps.dig?("workspace", "workspaceFolders")
    if options.try(&.["supported"]?) == true
      if id = options.try(&.["changeNotifications"]?).try(&.as_s?)
        @entries[id] = JSON.parse({id: id, method: FOLDERS}.to_json)
      end
    end
  end

  def folders? : Bool
    options = capabilities.dig?("workspace", "workspaceFolders")
    static = options.try(&.["supported"]?) == true && options.try(&.["changeNotifications"]?) == true
    static || @entries.values.any? { |entry| entry["method"] == FOLDERS }
  end

  def content?(scheme : String) : Bool
    static = capabilities.dig?("workspace", "textDocumentContent")
    if static.try(&.as_h?).try(&.["id"]?)
      static = nil
    end
    options(CONTENT, static).any? do |provider|
      provider["schemes"].as_a.any? { |entry| entry.as_s.compare(scheme, case_insensitive: true).zero? }
    end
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
        if entries.has_key?(id) || !allowed?(feature, item["registerOptions"]? || JSON::Any.new(nil))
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
    if method == FOLDERS
      options.raw.nil? || !!options.as_h?.try(&.empty?)
    elsif method == CONFIGURE
      options.raw.nil? || model.valid_type?("DidChangeConfigurationRegistrationOptions", options)
    elsif method == CONTENT
      model.valid_type?("TextDocumentContentRegistrationOptions", options)
    elsif method == NOTEBOOK
      model.valid_type?("NotebookDocumentSyncOptions", options)
    elsif method == WATCH
      model.valid_type?("DidChangeWatchedFilesRegistrationOptions", options)
    elsif FILES.any? { |name| method == "workspace/#{name}Files" }
      model.valid_type?("FileOperationRegistrationOptions", options)
    else
      false
    end
  end

  def watched?(path : String, kind : Int32) : Bool
    options(WATCH, nil).any? do |provider|
      provider["watchers"].as_a.any? do |watcher|
        mask = watcher["kind"]?.try(&.as_i?) || 7
        (mask & kind) != 0 && glob?(watcher["globPattern"], path)
      end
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
    glob?(pattern, path)
  end

  private def glob?(pattern, path)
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
