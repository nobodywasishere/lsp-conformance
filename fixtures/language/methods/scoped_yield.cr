class FormBuilder
  def field(name : Symbol)
  #   ^ label: field
    name.to_s
  end
end

def build_form(&)
  with FormBuilder.new yield
end

field_name = build_form do
  field(:email)
# ^ definition: field
end
p field_name
# ^ hover.type: String
