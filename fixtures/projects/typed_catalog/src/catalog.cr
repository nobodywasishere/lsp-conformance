module TypedCatalog
#      ^ label: module
  class Entry(T)
  #     ^ label: entry
    def initialize(@data : T)
    end

    def fetch_data : T
    #   ^ label: read
    #   ^ incomingCalls: lookup_label
      @data
    end
  end
end
