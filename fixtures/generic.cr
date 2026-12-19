class Parcel(T)
  def initialize(@item : T)
  end

  getter item
end

parcel = Parcel.new(42)
parcel.item
#      ^ hover.type: Int32
