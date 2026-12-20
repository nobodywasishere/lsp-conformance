require "spec"
require "./support/server"

describe Client do
  it "cancels the matching in-flight request and accepts subsequent responses" do
    with_client do |client|
      error = expect_raises(Client::ResponseError) do
        client.request("test/cancellable", nil, 1.second, cancel: true)
      end
      error.code.should eq(-32800)
      client.request("test/echo", {ok: 1})["ok"].should eq(1)
    end
  end

  it "escapes reserved characters in file paths" do
    Client.file_uri("/a b/#file.cr").should eq("file:///a%20b/%23file.cr")
  end

  it "handles callbacks and notifications before the response, then shuts down" do
    File.tempfile("session") do |log|
      client = Client.new(TestServer.command(log.path), Dir.current)

      begin
        caps = client.initialize_server(Dir.current)
        caps["hoverProvider"].as_bool.should be_true
        client.notify("initialized", {} of String => String)
      ensure
        client.close
      end

      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      messages.first["params"]["rootUri"].should eq(Client.file_uri(Dir.current))
      messages[1]["id"].should eq("callback")
      messages[1]["error"]["code"].should eq(-32601)
      messages.last(2).map(&.["method"].as_s).should eq(["shutdown", "exit"])
    end
  end

  it "frames Unicode using byte lengths and recovers after an RPC error" do
    with_client do |client|
      expect_raises(Client::ResponseError, /Unknown method/) do
        client.request("test/error", nil)
      end

      client.request("test/echo", {word: "💎"}).should eq(JSON.parse(%({"word":"💎"})))
    end
  end

  it "bounds blocked requests and notifications and retires the partial frame" do
    %w[request notify].each do |operation|
      client = Client.new(["/bin/sleep", "3"], Dir.current)
      # Serialization counts against the deadline. Allow time to reach
      # the blocked write while the child is still asleep.
      deadline = 500.milliseconds
      payload = {text: "x" * 2_000_000}

      begin
        expect_raises(Client::RequestTimeout, /Timeout: test/) do
          if operation == "request"
            client.request("test", payload, deadline)
          else
            client.notify("test", payload, deadline)
          end
        end
        client.process.input.closed?.should be_true
      ensure
        client.close
      end
    end
  end

  it "times out when a request receives no response" do
    with_client do |client|
      client.initialize_server(Dir.current)

      expect_raises(Exception, /Timeout: test\/ignore/) do
        client.request("test/ignore", nil, 25.milliseconds)
      end
    end
  end
end
