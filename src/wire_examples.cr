require "./wire_model"

class WireExamples
  getter model = WireModel.new
  getter text = File.read("protocol/sample.cr")
  getter groups : Hash(String, JSON::Any)
  @values : Hash(String, JSON::Any)

  def initialize(uri : String = "file:///sample.cr") : Nil
    data = JSON.parse(File.read("protocol/examples.json")).as_h
    @values = data.delete("values") { raise "Missing protocol values" }.as_h
    @values["$uri"] = JSON::Any.new(uri)
    @values["$text"] = JSON::Any.new(text)
    @groups = data.transform_values { |value| expand(value) }
    validate
  end

  private def expand(value, depth = 0) : JSON::Any
    if depth > 64
      raise "Recursive protocol example"
    end

    case raw = value.raw
    when Hash
      JSON::Any.new(raw.transform_values { |child| expand(child, depth + 1) })
    when Array
      JSON::Any.new(raw.map { |child| expand(child, depth + 1) })
    when String
      if raw.starts_with?('$')
        return expand(@values[raw], depth + 1)
      end

      value
    else
      value
    end
  end

  private def validate
    remaining = model.methods.keys.to_set
    groups.each_value do |group|
      group.as_h.each do |method, example|
        unless remaining.delete(method)
          raise "Unknown or repeated method: #{method}"
        end

        fields = model.methods[method]["result"]? ? %w[params result] : %w[params]
        unless fields.size == example.as_a.size
          raise "Expected #{fields} for #{method}"
        end

        fields.each_with_index do |field, index|
          unless model.valid?(method, field, example[index])
            raise "Invalid #{method} #{field}: #{example[index]}"
          end
        end
      end
    end

    unless remaining.empty?
      raise "Missing examples for #{remaining.join(", ")}"
    end
  end
end
