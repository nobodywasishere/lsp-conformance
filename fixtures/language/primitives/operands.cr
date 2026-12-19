def observe_register(input : UInt32)
#                    ^ label: parameter
  asm("" :: "r"(input) : : "volatile")
  #             ^ label: operand
  #             ^ definition: parameter
  #             ^ semanticTokensRange: parameter
  #             ^ references: parameter, operand, returned
  #             ^ rename: value -> parameter=input value, operand, returned | parameter, operand, returned
  input
# ^ label: returned
end

observed = observe_register(8_u32)
p observed
# ^ hover.type: UInt32
