def tree_depth(depth : Int32)
  if depth <= 0
    0
  else
    1 + tree_depth(depth - 1)
  end
end

depth = tree_depth(5)
p depth
# ^ hover.type: Int32

def fail_lookup : NoReturn
  raise KeyError.new("missing")
end

def guaranteed_entry(input : String?)
  input || fail_lookup
end

entry = guaranteed_entry("item")
p entry
# ^ hover.type: String
