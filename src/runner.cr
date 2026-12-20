require "./run_export"
require "file_utils"
require "./benchmark"
require "./report"
require "./fixture"

module Runner
  def self.run(name : String, command : Array(String), project : Project,
               report : Report, output : IO = STDOUT, server_logs : IO? = nil, export : RunExport? = nil) : Nil
    temporary = File.tempname("lsp-conformance")
    Dir.mkdir(temporary)

    begin
      root = File.realpath(temporary)

      project.support_files.each do |path|
        File.copy(path, project.destination(root, path))
      end

      documents = project.files.map do |file|
        destination = project.destination(root, file.path)
        File.write(destination, file.text)

        Document.new(file.path, Client.file_uri(destination), file.text,
          file.checks, file.labels, file.edit, file.after_checks)
      end

      log = server_logs.try { |stream| ServerLog.new(name, stream) }
      if name == "crystal"
        tools = CompilerTools.new(command, root, log)
        suite = CompilerSuite.new(tools, documents, !project.name.empty?, report.verbose? ? output : nil)
        suite.run
        report.add(name, suite, project.name)
      else
        run_session(name, command, root, documents, report, output, project.name, log, export)
      end
    ensure
      log.try(&.finish)
      FileUtils.rm_rf(temporary)
    end
  end

  private def self.run_session(name, command, root, documents, report, output, workspace, log, export)
    start = Time.instant
    client = Client.new(command, root, log)
    sampler = MemorySampler.new(client.process.pid.to_i64, report.tree_rss?)
    capabilities = client.initialize_server(root)
    init_ms = (Time.instant - start).total_milliseconds
    client.notify("initialized", {} of String => String)

    details = report.verbose? ? output : nil
    suite = Suite.new(client, capabilities, documents, !workspace.empty?, details)
    suite.run(check_only: report.check_only?)

    end_rss = sampler.sample
    export.try &.session(name, workspace, client.server_info, suite, init_ms, sampler.peak, end_rss)
    report.add(name, suite, init_ms, sampler.peak, end_rss, workspace)
  ensure
    sampler.try(&.stop)
    client.try(&.close)
  end
end
