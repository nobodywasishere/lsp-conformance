struct CachedText
  getter value : String

  def initialize(@value : String)
  end
end

class TextCache
  def initialize(@entry : CachedText?)
  end

  def shorthand
  #   ^ label: shorthand
    @entry.try(&.value)
  end

  def explicit
  #   ^ label: explicit
    @entry.try do |entry|
      entry.value
    end
  end
end

class TextIndex
  @docs = {"a" => "text"}

  def lookup(key : String)
  #   ^ label: lookup
    @docs[key]?.try do |text|
      [text]
    end
  end
end

cache = TextCache.new(CachedText.new("text"))
short = cache.shorthand
#    ^ inlayHint.type: String?
#              ^ definition: shorthand
#              ^ hover.type: String?
full = cache.explicit
#   ^ inlayHint.type: String?
#             ^ definition: explicit
#             ^ hover.type: String?
index = TextIndex.new
found = index.lookup("a")
#    ^ inlayHint.type: Array(String)?
#             ^ definition: lookup
#             ^ hover.type: Array(String)?
p short
# ^ hover.type: String?
p full
# ^ hover.type: String?
p found
# ^ hover.type: Array(String)?
