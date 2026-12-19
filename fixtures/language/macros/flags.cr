{% if flag?(:darwin) %}
  PLATFORM_NAME = "macOS"
{% elsif flag?(:linux) %}
  PLATFORM_NAME = "Linux"
{% else %}
  PLATFORM_NAME = "other"
{% end %}

{% if flag?(:bits64) %}
  POINTER_BITS = 64
{% else %}
  POINTER_BITS = 32
{% end %}

platform = PLATFORM_NAME
p platform
# ^ hover.type: String
bits = POINTER_BITS
p bits
# ^ hover.type: Int32
target = {{Crystal::TARGET_TRIPLE}}
p target
# ^ hover.type: String
