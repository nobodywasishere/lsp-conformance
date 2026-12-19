def compiler_barrier(value : UInt32)
#   ^ label: barrier
  asm("" ::: "memory" : "volatile")
  value
end

after_barrier = compiler_barrier(4_u32)
#               ^ definition: barrier
p after_barrier
# ^ hover.type: UInt32
