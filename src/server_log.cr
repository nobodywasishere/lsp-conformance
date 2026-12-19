# Process can split a line (or a UTF-8 character) across writes. Forward
# chunks as bytes so even a very long line needs no extra buffering.
class ServerLog < IO
  @line_start = true

  def initialize(name : String, @output : IO) : Nil
    @prefix = "[#{name}] "
  end

  def read(slice : Bytes) : Int32
    raise IO::Error.new("Server log is write-only")
  end

  def write(slice : Bytes) : Nil
    until slice.empty?
      if @line_start
        @output << @prefix
      end

      newline = slice.index('\n'.ord.to_u8)
      length = newline ? newline + 1 : slice.size
      @output.write(slice[0, length])
      @line_start = !newline.nil?
      slice = slice[length..]
    end
  end

  def finish : Nil
    unless @line_start
      @output.puts
      @line_start = true
    end

    @output.flush
  end
end
