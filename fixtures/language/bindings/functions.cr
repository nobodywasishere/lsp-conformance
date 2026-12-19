# Type-check only: these names do not refer to a linked library.
lib LibSampleAPI
  type Handle = Void*
  fun open_handle = sample_open : Handle
  #   ^ label: open_function
  fun read_count(handle : Handle, count : Int32*) : Bool
  fun accept_label(bytes : UInt8*) : UInt32
  $sample_status : Int16
end

handle = LibSampleAPI.open_handle
#                     ^ definition: open_function
p handle
# ^ hover.type: LibSampleAPI::Handle
success = LibSampleAPI.read_count(handle, out count)
p count
# ^ hover.type: Int32
p success
# ^ hover.type: Bool
status = LibSampleAPI.sample_status
p status
# ^ hover.type: Int16

struct NativeLabel
  def to_unsafe
    "data".to_unsafe
  end
end

length = LibSampleAPI.accept_label(NativeLabel.new)
p length
# ^ hover.type: UInt32
