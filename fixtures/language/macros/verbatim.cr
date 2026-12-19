macro install_counter
#     ^ label: factory
#     ^ semanticTokens: macro
  {% verbatim do %}
    def count_fields
      {{ @type.instance_vars.size }}
    end
  {% end %}
end

class InvoiceFields
  def initialize(@price : Int32, @units : Int32)
  end

  install_counter
# ^ definition: factory
end

count = InvoiceFields.new(4, 3).count_fields
#                               ^ completion.includes: count_fields
p count
# ^ hover.type: Int32
