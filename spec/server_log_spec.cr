require "spec"
require "../src/server_log"

describe ServerLog do
  it "prefixes each line across writes, including blank and unterminated lines" do
    output = IO::Memory.new
    log = ServerLog.new("liger", output)

    log << "shard." << "yml not found\n\nfallback"
    log.finish
    log.finish

    output.to_s.should eq("[liger] shard.yml not found\n[liger] \n[liger] fallback\n")
    output.closed?.should be_false
  end

  it "preserves split UTF-8 and CRLF without adding a trailing blank line" do
    output = IO::Memory.new
    log = ServerLog.new("lattice", output)
    bytes = "💎\r\n".to_slice

    log.write(bytes[0, 2])
    log.write(bytes[2..])
    log.finish

    output.to_s.should eq("[lattice] 💎\r\n")
  end

  it "does not emit a prefix for empty streams" do
    output = IO::Memory.new
    log = ServerLog.new("quiet", output)

    log.write(Bytes.empty)
    log.finish

    output.to_s.should be_empty
  end
end
