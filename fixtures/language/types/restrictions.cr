def first_field(row : Tuple(_, String))
  row[0]
end

field = first_field({1_u8, "name"})
p field
# ^ hover.type: UInt8

def duplicate_type(value : T, other : T) forall T
  {value, other}
end

same = duplicate_type('a', 'b')
p same
# ^ hover.type: Tuple(Char, Char)

def build_values(type : T.class) forall T
  [] of T
end

values = build_values(UInt64)
p values
# ^ hover.type: Array(UInt64)

alias RecursiveValue = String | Array(RecursiveValue)

def value_label(value : RecursiveValue) : String
  case value
  when String then value
  else value_label(value.first)
  end
end

label = value_label(["name"] of RecursiveValue)
p label
# ^ hover.type: String
