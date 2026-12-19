stock = {% if flag?(:fixture_labels) %}
          "forty"
        {% else %}
          40
        {% end %}

puts stock.inspect
#    ^ hover.type: Int32
