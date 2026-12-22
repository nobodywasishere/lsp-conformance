require "spec"
require "./support/server"

describe Client do
  it "correlates pipelined replies, including errors and intervening callbacks" do
    with_client do |client|
      requests = %w[test/defer test/release test/error].map { |method| {method, JSON.parse("{}")} }
      replies = client.pipeline(requests).compact
      replies.size.should eq(3)
      replies[0][0]["result"].should eq("first")
      replies[1][0]["result"].should eq("second")
      replies[2][0]["error"]["code"].should eq(-32601)
      replies[0][1].should be >= replies[1][1]
      client.request("test/echo", {ok: 1})["ok"].should eq(1)
    end
  end

  it "reports how the server exited, even after giving up once" do
    with_client do |client|
      client.request("test/echo", {ok: 1}, name: "named")["ok"].should eq(1)
      client.exit_status(20.milliseconds).should be_nil
      client.notify("exit", nil)
      client.exit_status(5.seconds).try(&.exit_code).should eq(0)
      client.exit_status(5.seconds).try(&.exit_code).should eq(0)
    end
  end

  it "retains answers at the group deadline and ignores late replies in the next batch" do
    with_client do |client|
      client.initialize_server(Dir.current)
      requests = %w[test/defer test/echo].map { |method| {method, JSON.parse("{}")} }
      client.pipeline(requests.first(0)).should be_empty
      replies = client.pipeline(requests, 200.milliseconds)
      replies[0].should be_nil
      replies.compact.first[0]["result"].as_h.should be_empty
      client.pipeline([{"test/release", JSON.parse("{}")}])
      client.pipeline(requests.last(1)).compact.first[0]["result"].as_h.should be_empty
    end
  end

  it "keeps replies when a callback exhausts the deadline before writing" do
    with_client do |client|
      client.initialize_server(Dir.current)
      client.observer = ->(_method : String, _params : JSON::Any) : Nil { sleep 250.milliseconds }
      requests = %w[test/echo test/defer test/release].map { |method| {method, JSON.parse("{}")} }
      replies = client.pipeline(requests, 150.milliseconds)
      replies.compact.first[0]["result"].as_h.should be_empty
      replies.skip(1).should eq([nil, nil])
      client.process.input.closed?.should be_false
      client.request("test/echo", {ok: 1})["ok"].should eq(1)
    end
  end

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

  it "fails every request at once after the server exits" do
    client = Client.new(["/usr/bin/true"], Dir.current)
    begin
      2.times do
        start = Time.instant
        expect_raises(Client::ConnectionLost) { client.request("test", nil) }
        (Time.instant - start).should be < 5.seconds
      end
    ensure
      client.close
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
