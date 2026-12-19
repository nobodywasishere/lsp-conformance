@[Flags]
enum Permission : UInt8
#    ^ label: permissions
  Read
  # @0 documentSymbol.includes: Permission
  Write
end

rights = Permission::Read | Permission::Write
#        ^ definition: permissions
p rights
# ^ hover.type: Permission
readable = rights.includes?(Permission::Read)
p readable
# ^ hover.type: Bool
raw = rights.value
p raw
# ^ hover.type: UInt8

enum Compass
  North
  South
end

def heading(direction : Compass)
  direction
end

direction = heading(:north)
p direction
# ^ hover.type: Compass
