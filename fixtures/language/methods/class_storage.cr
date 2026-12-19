class CountedBatch
  @@total = 0

  def self.total
  #        ^ label: reader
    @@total
  end
end

class CountedChild < CountedBatch
  @@total = 10
end

parent_count = CountedBatch.total
p parent_count
# ^ hover.type: Int32
count = CountedChild.total
#                    ^ definition: reader
#                    ^ completion.includes: total
p count
# ^ hover.type: Int32
