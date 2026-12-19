require "json"
require "uri"

class Client
  @id = 0
  @messages = Channel(JSON::Any | Exception).new
  getter process : Process

  def self.file_uri(path : String) : String
    URI.new(scheme: "file", host: "", path: URI.encode_path(path)).to_s
  end

  def initialize_server(root : String) : JSON::Any
    uri = Client.file_uri(root)
    response = request("initialize", {
      processId:        Process.pid,
      rootUri:          uri,
      rootPath:         root,
      workspaceFolders: [{uri: uri, name: "fixtures"}],
      capabilities:     {
        textDocument: {
          hover:      {contentFormat: ["markdown", "plaintext"]},
          definition: {linkSupport: true},
        },
      },
    })
    response["capabilities"]
  end

  def initialize(command : Array(String), root : String) : Nil
    @process = Process.new(command.first, command.skip(1), chdir: root,
      input: :pipe, output: :pipe, error: :inherit)
    spawn do
      loop { @messages.send(read_frame(@process.output)) }
    rescue ex
      @messages.send(ex) unless @messages.closed?
    end
  end

  private def read_frame(io)
    length = nil
    while !(header = io.read_line.strip).empty?
      key, _, value = header.partition(':')
      length = value.strip.to_i if key.downcase == "content-length"
    end
    JSON.parse(io.read_string(length || raise "Missing Content-Length"))
  end

  private def write(message)
    body = message.to_json
    io = process.input
    io << "Content-Length: #{body.bytesize}\r\n\r\n" << body
    io.flush
  end

  def notify(method : String, params : (NamedTuple | Hash)?) : Nil
    write({jsonrpc: "2.0", method: method, params: params})
  end

  def request(method : String, params : NamedTuple?, limit : Time::Span = 10.seconds) : JSON::Any
    @id += 1
    write({jsonrpc: "2.0", id: @id, method: method, params: params})
    deadline = Time.instant + limit
    loop do
      remaining = deadline - Time.instant
      raise "Timeout: #{method}" if remaining <= Time::Span.zero
      select
      when msg = @messages.receive
        raise msg if msg.is_a?(Exception)
        next unless id = msg["id"]?
        if msg["method"]?
          write({jsonrpc: "2.0", id: id, error: {code: -32601, message: "Unsupported client method"}})
        elsif id.as_i? == @id
          if error = msg["error"]?
            raise "RPC: #{error}"
          end
          return msg["result"]
        end
      when timeout(remaining)
        raise "Timeout: #{method}"
      end
    end
  end

  def close : Nil
    request("shutdown", nil, 1.second)
    notify("exit", nil)
  rescue
    # The server may already have exited.
  ensure
    @messages.close
    process.input.close rescue nil
    done = Channel(Nil).new(1)
    spawn do
      process.wait
      done.send(nil)
    end
    select
    when done.receive
    when timeout(1.second)
      process.signal(Signal::KILL) rescue nil
      done.receive
    end
  end
end
