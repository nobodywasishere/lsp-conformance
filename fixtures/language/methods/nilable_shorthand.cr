class OptionalSink
#     ^ label: sink
  def store(name : String)
  #   ^ label: method
    name.size
  end
end

def save_optional(target : OptionalSink?)
#                          ^ definition: sink
  short = target.try &.store("x")
  #                    ^ label: terse
  #                    ^ definition: method
  #                    ^ completion.includes: store
  #                    ^ references: method, terse, expanded, guarded
  full = target.try { |sink| sink.store("x") }
  #                               ^ label: expanded
  #                               ^ definition: method
  #                               ^ completion.includes: store
  direct = target.store("x") if target
  #               ^ label: guarded
  #               ^ definition: method
  p short
  # ^ hover.type: Int32?
  p full
  # ^ hover.type: Int32?
  p direct
  # ^ hover.type: Int32?
end

save_optional(ARGV.empty? ? nil : OptionalSink.new)
