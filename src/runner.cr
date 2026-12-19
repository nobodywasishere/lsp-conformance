require "file_utils"
require "./benchmark"
require "./report"

record Fixture, path : String, text : String, checks : Array(Check) do
  def self.load_all : Array(Fixture)
    Dir.glob("fixtures/**/*.cr").sort.map do |path|
      source = File.read(path)
      # Preserve line numbers without leaking answers into hover docs.
      text = source.gsub(/^[ \t]*#[ \t]*\^.*$/, "")
      new(path, text, Check.parse(source))
    end
  end

  def write_to(root : String) : Document
    destination = File.join(root, path)
    Dir.mkdir_p(File.dirname(destination))
    File.write(destination, text)
    Document.new(path, Client.file_uri(destination), text, checks)
  end
end

module Runner
  def self.run(name : String, command : Array(String), fixtures : Array(Fixture), report : Report) : Nil
    temporary = File.tempname("lsp-conformance")
    Dir.mkdir(temporary)
    begin
      root = File.realpath(temporary)
      documents = fixtures.map(&.write_to(root))
      run_session(name, command, root, documents, report)
    ensure
      FileUtils.rm_rf(temporary)
    end
  end

  private def self.run_session(name, command, root, documents, report)
    start = Time.instant
    client = Client.new(command, root)
    sampler = MemorySampler.new(client.process.pid.to_i64)
    capabilities = client.initialize_server(root)
    init_ms = (Time.instant - start).total_milliseconds
    client.notify("initialized", {} of String => String)

    suite = Suite.new(client, capabilities, documents)
    suite.run

    end_rss = sampler.sample
    report.add(name, suite, init_ms, sampler.peak, end_rss)
  ensure
    sampler.try(&.stop)
    client.try(&.close)
  end
end
