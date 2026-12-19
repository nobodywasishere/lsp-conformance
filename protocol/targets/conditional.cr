platform = {% if flag?(:linux) %}
             ARGV.first?
           {% elsif flag?(:darwin) %}
             ARGV.empty? ? :desktop : 1
           {% else %}
             false
           {% end %}

processor = {% if flag?(:aarch64) %}
              1_u64
            {% elsif flag?(:x86_64) %}
              1_i64
            {% else %}
              0
            {% end %}

puts platform
#    ^ hover.type: $platform
puts processor
#    ^ hover.type: $processor
