abstract class FileReader
  abstract def read_size : Int32
end

class TextReader < FileReader
#     ^ diagnostic: error
#     ^ after.diagnostic.noErrors: true
  def size : Int32
  #   ^ edit: read_size : Int32
    3
  end
end

p TextReader.new
