require "spec"
require "../src/lifecycle_fixture"
require "./support/server"

private def display_request(display, params)
  packet = JSON.parse({jsonrpc: "2.0", id: 1, method: ShowDocument::METHOD, params: params}.to_json)
  replies = [] of JSON::Any
  display.receive(packet) { |reply| replies << JSON.parse(reply.to_json) }
  replies.first
end

describe ShowDocument do
  it "simulates focus and UTF-16 selections only on remembered snapshots" do
    display = ShowDocument.new(WireModel.new)
    path = "/fixture/#{ShowDocument::FILE}"
    uri = Client.file_uri(path)
    display.remember(path, LifecycleFixture.load("display").text.gsub("\n", "\r\n"))
    display.remember("/fixture/other.cr", "other = 42")
    range = {start: {line: 1, character: 14}, end: {line: 1, character: 19}}
    request = {uri: uri, takeFocus: true, selection: range}
    display_request(display, request)["result"]["success"].as_bool.should be_true
    display.visible.should eq(path)
    display.focused.should eq(path)
    display.selection.should eq({ {1, 14}, {1, 19} })

    display_request(display, request.merge(external: true))["result"]["success"].as_bool.should be_false
    display_request(display, {uri: "file:///fixture/other.cr", takeFocus: 1})["error"]["code"].should eq(-32602)
    display.visible.should eq(path)
    display.selection.should eq({ {1, 14}, {1, 19} })

    display_request(display, {uri: "file:///fixture/other.cr", takeFocus: false})
    display.visible.should eq("/fixture/other.cr")
    display.focused.should eq(path)
    display.selection.should be_nil
    extended = range.merge(end: {line: 1, character: 100})
    display_request(display, {uri: uri, selection: extended})
    display.selection.should eq({ {1, 14}, {1, 20} })
  end

  it "refuses real files outside the snapshot set and never loads them on demand" do
    display = ShowDocument.new(WireModel.new)
    path = File.expand_path("protocol/lifecycle/display.cr")
    display_request(display, {uri: Client.file_uri(path)})["result"]["success"].as_bool.should be_false
    display.visible.should be_nil
  end

  it "does not advertise or handle display requests outside lifecycle mode" do
    File.tempfile("display") do |log|
      client = Client.new(LifecycleServer.command(log.path, "messages-document-local"), Dir.current)
      begin
        client.initialize_server(Dir.current)
        client.notify("initialized", {} of String => String)
        client.dispatch_pending(100.milliseconds)
      ensure
        client.close
      end
      messages = File.read_lines(log.path).map { |line| JSON.parse(line) }
      messages.first["params"]["capabilities"].dig?("window", "showDocument").should be_nil
      replies = messages.reject(&.["method"]?)
      replies.size.should eq(4)
      replies.all? { |reply| reply["error"]["code"] == -32601 }.should be_true
    end
  end
end
