message = <<-NOTE
#            ^ label: opening
#            ^ linkedEditingRange: opening, closing
  The word NOTE in this line is ordinary text.
  NOTE
# ^ label: closing
# ^ linkedEditingRange: opening, closing

other = <<-NOTE
  An independent heredoc.
  NOTE
puts message, other
