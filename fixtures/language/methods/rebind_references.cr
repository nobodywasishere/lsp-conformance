class ReadingSource
  def read_sample
  #   ^ label: original
  #   ^ references: original, fixed, dynamic
  #   ^ after.references: original, fixed
    1
  end
end

class OtherSource
  def read_sample
  #   ^ label: other
    2
  end
end

p ReadingSource.new.read_sample
#                   ^ label: fixed
source = ReadingSource.new
#        ^ edit: OtherSource.new
p source.read_sample
#        ^ label: dynamic
#        ^ definition: original
