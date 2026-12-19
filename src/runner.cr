require "file_utils"
require "./benchmark"
require "./report"
require "./fixture"

module Runner
  def self.run(name : String, command : Array(String), project : Project,
               report : Report, output : IO = STDOUT) : Nil
    temporary = File.tempname("lsp-conformance")
    Dir.mkdir(temporary)

    begin
      root = File.realpath(temporary)

      documents = project.files.map do |file|
        relative = file.path.lchop("fixtures/projects/#{project.name}/")
        destination = File.join(root, relative)

        Dir.mkdir_p(File.dirname(destination))
        File.write(destination, file.text)
        Document.new(file.path, Client.file_uri(destination), file.text, file.checks, file.labels)
      end

      unless project.name.empty?
        name = "#{name}/#{project.name}"
      end

      run_session(name, command, root, documents, report, output, shared_labels: !project.name.empty?)
    ensure
      FileUtils.rm_rf(temporary)
    end
  end

  private def self.run_session(name, command, root, documents, report, output, shared_labels)
    start = Time.instant
    client = Client.new(command, root)
    sampler = MemorySampler.new(client.process.pid.to_i64)
    capabilities = client.initialize_server(root)
    init_ms = (Time.instant - start).total_milliseconds
    client.notify("initialized", {} of String => String)

    suite = Suite.new(client, capabilities, documents, shared_labels, output)
    suite.run

    end_rss = sampler.sample
    report.add(name, suite, init_ms, sampler.peak, end_rss)
  ensure
    sampler.try(&.stop)
    client.try(&.close)
  end
end
