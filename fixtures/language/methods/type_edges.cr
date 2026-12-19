class RoadTransport
#     ^ subtypes: CityTransport
end

class WaterTransport
end

class CityTransport < RoadTransport
#     ^ supertypes: RoadTransport
#     ^ after.supertypes: WaterTransport
#                     ^ edit: WaterTransport
end

CityTransport.new
