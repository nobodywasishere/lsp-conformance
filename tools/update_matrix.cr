require "./coverage_matrix"

matrix = CoverageMatrix.new
if path = ARGV.first?
  matrix.verify_reference(File.read(path))
  puts "Crystal 1.22 reference navigation matches #{CoverageMatrix::PAGES}"
end

File.write(CoverageMatrix::OUTPUT, matrix.render)
puts "Updated #{CoverageMatrix::OUTPUT}"
