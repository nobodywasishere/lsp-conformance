def collect_last(entries : Array(String))
  last = nil
# ^ label: initial
  update = ->(entry : String) { last = entry }
  #                             ^ label: write
  entries.each { |entry| update.call(entry) }
  p last
  # ^ label: probe
  # ^ hover.type: String?
  # ^ references: initial, write, probe, returned
  # ^ documentHighlight: initial, write, probe, returned
  # ^ rename: latest -> initial, write, probe, returned
  last
# ^ label: returned
end

latest_entry = collect_last(ARGV)
p latest_entry
# ^ hover.type: String?
