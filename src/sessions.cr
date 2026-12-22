require "./runner"

# Run one server on every project, several at a time if asked. Each
# session has its own process and workspace.
class Sessions
  def initialize(@name : String, @command : Array(String), @projects : Array(Project), @report : Report,
                 @logs : IO? = nil, @export : RunExport? = nil, @output : IO = STDOUT, @errors : IO = STDERR) : Nil
  end

  # Return whether every session completed. Keep each one's details
  # together by printing them when it ends.
  def run(jobs : Int32) : Bool
    queue = Channel(Project).new(@projects.size)
    @projects.each { |project| queue.send(project) }
    queue.close
    results = Channel(Bool).new

    jobs.times do
      spawn do
        while project = queue.receive?
          results.send(session(project))
        end
      end
    end

    Array.new(@projects.size) { results.receive }.all?
  end

  private def session(project)
    details = IO::Memory.new
    failure = Runner.run(@name, @command, project, @report, details, @logs, @export)
    failure.nil?
  rescue ex
    failure = ex.message || ex.class.name
    false
  ensure
    @output << details
    if failure
      @errors.puts "#{@name} #{project.name}: #{failure}"
    end
  end
end
