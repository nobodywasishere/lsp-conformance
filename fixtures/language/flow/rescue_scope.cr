def read_integer(text : String)
  result = begin
    parsed = text.to_i
  # ^ label: number
    parsed
  # ^ definition: number
  rescue problem : ArgumentError
  #      ^ label: exception
    reason = problem.message
    #        ^ label: caught
    #        ^ definition: exception
    #        ^ references: exception, caught
    #        ^ rename: error -> exception, caught
    #                ^ completion.includes: message
    p reason
    # ^ hover.type: String?
    :invalid
  ensure
    p parsed
    # ^ hover.type: Int32?
  end
  result
end

converted = read_integer("7")
p converted
# ^ hover.type: Int32 | Symbol
