class HookCatalog
  macro method_added(method)
    {% if method.name == "lookup" %}
      def self.lookup_arity
        {{method.args.size}}
      end
    {% end %}
  end

  macro finished
    def self.has_lookup?
      {{@type.has_method?(:lookup)}}
    end
  end

  def lookup(key : Symbol)
    key.to_s
  end
end

arity = HookCatalog.lookup_arity
p arity
# ^ hover.type: Int32
known = HookCatalog.has_lookup?
p known
# ^ hover.type: Bool
