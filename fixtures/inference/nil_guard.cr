def print_title(title : String?) : Nil
  unless title
    return
  end

  puts title
  #    ^ hover.type: String
  #    ^ hover.excludes: Nil
end

print_title(ARGV.first?)
