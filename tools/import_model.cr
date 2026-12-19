require "json"

# Regenerate from the LSP 3.18 meta model; see protocol/README.md.
# Strip prose and version annotations while preserving wire types.
def compact_model(value : JSON::Any) : JSON::Any
  case raw = value.raw
  when Hash
    omitted = %w[documentation since sinceTags deprecated]
    JSON::Any.new(raw.reject { |key, _| omitted.includes?(key) }.transform_values { |item| compact_model(item) })
  when Array
    JSON::Any.new(raw.map { |item| compact_model(item) })
  else
    value
  end
end

model = JSON.parse(File.read(ARGV.first))
unless model["metaData"]["version"] == "3.18.0"
  abort "Expected the LSP 3.18.0 model"
end

File.open("protocol/model.json", "w") do |file|
  file.puts "{"
  file.puts %("metaData":#{model["metaData"].to_json},)
  sections = %w[requests notifications structures typeAliases enumerations]
  sections.each_with_index do |section, index|
    file.puts %("#{section}":[)
    file.puts model[section].as_a.join(",\n") { |entry| compact_model(entry).to_json }
    file.puts index == sections.size - 1 ? "]" : "],"
  end
  file.puts "}"
end
