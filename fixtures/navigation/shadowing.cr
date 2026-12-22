def print_left(value : String) : Nil
#              ^ label: left
  puts value
  #    ^ label: usage
  #    ^ references: left, usage
  #    ^ references.excludes: right
  #    ^ rename: input -> left=value input, usage | left, usage
end

def print_right(value : Int32) : Nil
#               ^ label: right
  puts value
  #    ^ label: right_usage
end

print_left("x")
print_right(1)
