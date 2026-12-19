require "json"

# Structural checks for the opt-in protocol run. LSP objects are open:
# extensions are welcome, required fields and present optionals must typecheck.
class WireModel
  getter methods = {} of String => JSON::Any

  def self.request_id?(id : JSON::Any) : Bool
    id.raw.is_a?(String) || !!id.as_i64?.try(&.in?(Int32::MIN..Int32::MAX))
  end

  @types = {} of String => JSON::Any

  def initialize(path : String = "protocol/model.json", @optional_nulls : Bool = false) : Nil
    model = JSON.parse(File.read(path))
    %w[requests notifications].each do |section|
      model[section].as_a.each { |item| @methods[item["method"].as_s] = item }
    end

    %w[structures typeAliases enumerations].each do |section|
      model[section].as_a.each { |item| @types[item["name"].as_s] = item }
    end
  end

  def valid?(method : String, field : String, value : JSON::Any) : Bool
    if schema = methods[method][field]?
      accepts?(schema, value)
    else
      value.raw.nil?
    end
  end

  def valid_type?(name : String, value : JSON::Any) : Bool
    reference?(name, value)
  end

  private def accepts?(schema, value) : Bool
    case schema["kind"].as_s
    when "base"          then primitive?(schema["name"].as_s, value.raw)
    when "reference"     then reference?(schema["name"].as_s, value)
    when "literal"       then structure?(schema["value"], value)
    when "stringLiteral" then value == schema["value"]
    when "or"            then schema["items"].as_a.any? { |item| accepts?(item, value) }
    when "array"         then !!value.as_a?.try(&.all? { |item| accepts?(schema["element"], item) })
    when "map"           then !!value.as_h?.try(&.all? { |_, item| accepts?(schema["value"], item) })
    when "tuple"         then tuple?(schema["items"].as_a, value)
    else                      raise "Unknown LSP schema: #{schema}"
    end
  end

  private def tuple?(items, value)
    array = value.as_a? || return false
    array.size == items.size && items.each_with_index.all? { |item, index| accepts?(item, array[index]) }
  end

  private def primitive?(name, raw)
    case name
    when "null"                         then raw.nil?
    when "boolean"                      then raw.is_a?(Bool)
    when "string", "DocumentUri", "URI" then raw.is_a?(String)
    when "integer"                      then raw.is_a?(Int64) && raw.in?(Int32::MIN..Int32::MAX)
    when "uinteger"                     then raw.is_a?(Int64) && raw.in?(0..Int32::MAX)
    when "decimal"                      then raw.is_a?(Number)
    else                                     false
    end
  end

  private def reference?(name, value) : Bool
    if name == "LSPAny"
      return true
    end

    schema = @types[name]
    if schema["properties"]?
      return structure?(schema, value)
    end

    if values = schema["values"]?
      unless schema["supportsCustomValues"]? == true
        return values.as_a.any? { |entry| entry["value"] == value }
      end
    end

    accepts?(schema["type"], value)
  end

  private def structure?(schema, value) : Bool
    object = value.as_h? || return false

    %w[extends mixins].each do |key|
      if bases = schema[key]?
        unless bases.as_a.all? { |base| accepts?(base, value) }
          return false
        end
      end
    end

    schema["properties"].as_a.all? do |field|
      if member = object[field["name"].as_s]?
        (@optional_nulls && member.raw.nil? && field["optional"]? == true) || accepts?(field["type"], member)
      else
        field["optional"]? == true
      end
    end
  end
end
