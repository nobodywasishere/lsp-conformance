reserve = {% if flag?(:fixture_labels) %}
            "ten"
          {% else %}
            10
          {% end %}

puts reserve.inspect
#    ^ hover.type: Int32
