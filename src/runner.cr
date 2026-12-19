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

        Document.new(file.path, Client.file_uri(destination), file.text,
          file.checks, file.labels, file.edit, file.after_checks)
      end

      run_session(name, command, root, documents, report, output, project.name)
    ensure
      FileUtils.rm_rf(temporary)
    end
  end

  private def self.run_session(name, command, root, documents, report, output, workspace)
    start = Time.instant
    client = Client.new(command, root)
    sampler = MemorySampler.new(client.process.pid.to_i64)
    capabilities = client.initialize_server(root)
    init_ms = (Time.instant - start).total_milliseconds
    client.notify("initialized", {} of String => String)

    details = report.verbose? ? output : nil
    suite = Suite.new(client, capabilities, documents, !workspace.empty?, details)
    suite.run

    end_rss = sampler.sample
    report.add(name, suite, init_ms, sampler.peak, end_rss, workspace)
  ensure
    sampler.try(&.stop)
    client.try(&.close)
  end
end
