annotation PublicName
#          ^ label: annotation_def
end

@[PublicName("entry")]
# ^ definition: annotation_def
class AnnotatedEntry
  def self.display_name
    {{@type.annotation(PublicName)[0]}}
  end
end

name = AnnotatedEntry.display_name
p name
# ^ hover.type: String

def storage_kind(value : T) forall T
  {% if T < Number %}
    :numeric
  {% else %}
    {{T.stringify}}
  {% end %}
end

numeric = storage_kind(42)
other = storage_kind("text")
p numeric
# ^ hover.type: Symbol
p other
# ^ hover.type: String
