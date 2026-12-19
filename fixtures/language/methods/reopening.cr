class WindowTitle
  def text
    "original"
  end
end

class WindowTitle
  def text
    previous_def.size
  end
end

size = WindowTitle.new.text
p size
# ^ hover.type: Int32

module VersionSource
  def version_label
  #   ^ label: provider
    "v1"
  end
end

class ReleaseTag
  extend VersionSource
end

version = ReleaseTag.version_label
#                    ^ definition: provider
p version
# ^ hover.type: String
