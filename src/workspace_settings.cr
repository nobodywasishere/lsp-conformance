require "json"
require "uri"
require "./editor_buffers"

class WorkspaceSettings
  REQUEST = "workspace/configuration"
  SECTION = "crystalFixture.compileFlags"
  TARGET  = "stock labels.cr"
  TRIPLE  = "crystalFixture.target"

  getter answered = 0
  getter rejected = 0
  getter scoped = Set(Bool).new
  getter targets = {} of String => String
  getter delivered = Set(String).new
  getter? explicit_scope = false
  property? changed = false

  def initialize(@root : String) : Nil
  end

  def answer(params : JSON::Any) : Array(JSON::Any)?
    items = params.as_h?.try(&.["items"]?).try(&.as_a?)
    unless items && items.all? { |item| valid?(item) }
      @rejected += 1
      return
    end

    @answered += 1
    items.map { |item| value(item) }
  end

  private def valid?(item)
    fields = item.as_h? || return false
    %w[scopeUri section].all? do |key|
      !fields.has_key?(key) || fields[key].raw.is_a?(String)
    end
  end

  private def value(item)
    section = item["section"]?.try(&.as_s) || ""
    unless section.in?("", "crystalFixture", SECTION, TRIPLE)
      return JSON::Any.new(nil)
    end

    uri = item["scopeUri"]?.try { |scope| EditorBuffers.parse_uri(scope.as_s) }
    path = uri.try { |address| EditorBuffers.local_path(address) }
    triple = path.try { |key| targets[key]? }
    if triple && section != SECTION
      delivered << triple
    end
    if section == TRIPLE
      return JSON::Any.new(triple)
    end

    scoped_value(path, section, triple)
  end

  private def scoped_value(path, section, triple)
    target = path == File.join(@root, TARGET)
    if target
      scoped << changed?
      unless section.empty?
        @explicit_scope = true
      end
    end

    flags = target && changed? ? ["fixture_labels"] : [] of String
    if section == SECTION
      return JSON.parse(flags.to_json)
    end
    settings = JSON.parse({compileFlags: flags}.to_json)
    if triple
      settings.as_h["target"] = JSON::Any.new(triple)
    end
    section == "crystalFixture" ? settings : JSON::Any.new({"crystalFixture" => settings})
  end
end
