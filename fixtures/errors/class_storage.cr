class ParcelBatch
  @@total = 0
end

class ParcelChild < ParcelBatch
  @@total = 10_u64
# ^ diagnostic: error
# ^ after.diagnostic.noErrors: true
  #         ^ edit: 10
end
