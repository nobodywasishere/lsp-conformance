lib LibConsoleExample
  fun log_message = example_log(format : UInt8*, ...) : Int32
  fun set_context(context : Void*) : Void
  fun install(callback : Int32 -> Void) : Bool
end

written = LibConsoleExample.log_message("%d", 42)
p written
# ^ hover.type: Int32
LibConsoleExample.set_context(nil)
installed = LibConsoleExample.install(->(value : Int32) { puts value })
p installed
# ^ hover.type: Bool

fun exported_count(size : UInt16) : UInt32
  size.to_u32
end

count = exported_count(42_u16)
p count
# ^ hover.type: UInt32
