module HasIdentifier
  macro included
    def identifier
      {{@type.name.stringify}}
    end
  end
end

class HookBase
  macro inherited
    def self.registered?
      true
    end
  end
end

class HookChild < HookBase
  include HasIdentifier
end

identifier = HookChild.new.identifier
p identifier
# ^ hover.type: String
registered = HookChild.registered?
p registered
# ^ hover.type: Bool

module ExtensionSource
  macro extended
    def self.level
      1_u8
    end
  end
end

class HookExtension
  extend ExtensionSource
end

level = HookExtension.level
p level
# ^ hover.type: UInt8
