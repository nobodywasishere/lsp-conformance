require "spec"
require "../src/lifecycle_run"
require "./support/server"

private def lifecycle(mode : String, &)
  root = File.tempname("lifecycle-spec")
  Dir.mkdir(root)
  log = File.join(root, "log")
  client = Client.new(LifecycleServer.command(log, mode), root)
  begin
    run = LifecycleRun.new(client, root, 100.milliseconds)
    run.exercise
  ensure
    client.close
  end

  messages = File.read_lines(log).map { |line| JSON.parse(line) }
  yield run.results, messages
ensure
  if root
    FileUtils.rm_rf(root)
  end
end

describe LifecycleRun do
  it "honors static filters without requiring dynamic registration or will requests" do
    lifecycle("static") do |results, _|
      results["workspace/willCreateFiles"].should eq("unsupported")
      results["workspace/didCreateFiles"].should eq("pass")
      results["workspace/didRenameFiles"].should eq("pass")
      results["workspace/didDeleteFiles"].should eq("pass")
    end
  end

  it "stops sending a revoked event and requires evidence before crediting deletion" do
    lifecycle("revoke") do |results, messages|
      results[Registrations::UNREGISTER].should eq("accepted")
      results["workspace/didCreateFiles"].should eq("unsupported")
      results["workspace/didDeleteFiles"].should eq("unobserved")
      messages.any? { |msg| msg["method"]? == "workspace/didCreateFiles" }.should be_false
    end
  end

  it "sends supported events without assuming a workspace index exists" do
    lifecycle("blind") do |results, messages|
      results["workspace/didCreateFiles"].should eq("unobserved")
      messages.any? { |msg| msg["method"]? == "workspace/symbol" }.should be_false
    end
  end

  it "sends will before disk changes and did afterwards and observes the new symbol URI" do
    lifecycle("dynamic") do |results, messages|
      results[Registrations::REGISTER].should eq("accepted")
      Registrations::FILES.each do |event|
        results["workspace/#{event}Files"].should eq("pass")
      end

      methods = messages.compact_map(&.["method"]?.try(&.as_s)).select(&.ends_with?("Files"))
      methods.should eq(Registrations::FILES.map { |event| "workspace/#{event}Files" })
      rename = messages.find! { |msg| msg["method"]? == "workspace/didRenameFiles" }
      rename["params"]["files"][0]["newUri"].as_s.should end_with("renamed%20parcel.cr")
    end
  end

  it "does not send lifecycle events or claim registration success without support" do
    lifecycle("silent") do |results, messages|
      results[Registrations::REGISTER].should eq("unobserved")
      results["workspace/didDeleteFiles"].should eq("unsupported")
      messages.compact_map(&.["method"]?.try(&.as_s)).should eq(%w[initialize initialized shutdown exit])
    end
  end

  it "detects a retained old location and a stale deleted file" do
    lifecycle("stale") do |results, _|
      results["workspace/didCreateFiles"].should eq("pass")
      results["workspace/didRenameFiles"].should eq("stale")
      results["workspace/didDeleteFiles"].should eq("stale")
      results[NotebookRun::REMOVE].should eq("stale")
      results[NotebookRun::CLOSE].should eq("stale")
    end
  end
end

describe NotebookRun do
  it "observes nested and flat outlines, structure changes, persistence and virtual cell removal" do
    lifecycle("dynamic") do |results, messages|
      [NotebookRun::OPEN, NotebookRun::EDIT, NotebookRun::INSERT, NotebookRun::REMOVE,
       NotebookRun::SAVE, NotebookRun::CLOSE].each { |key| results[key].should eq("pass") }
      model = WireModel.new
      events = messages.select { |msg| msg["method"]?.try(&.as_s.starts_with?("notebookDocument/")) }
      events.size.should eq(6)
      events.each do |event|
        model.valid?(event["method"].as_s, "params", event["params"]).should be_true
      end
      versions = events.first(4).map(&.["params"]["notebookDocument"]["version"].as_i)
      versions.should eq([1, 2, 3, 4])
      messages.any? { |msg| msg["method"]? == "textDocument/didOpen" }.should be_false
    end
  end

  it "falls back to workspace symbols and suppresses unrequested saves" do
    lifecycle("index") do |results, messages|
      results[NotebookRun::EDIT].should eq("pass")
      results[NotebookRun::SAVE].should eq("unsupported")
      results[NotebookRun::CLOSE].should eq("pass")
      messages.any? { |msg| msg["method"]?.in?(NotebookRun::SAVE, "textDocument/documentSymbol") }.should be_false
    end
  end

  it "detects symbols left over from a previous cell version" do
    lifecycle("stale-text") do |results, _|
      results[NotebookRun::OPEN].should eq("pass")
      results[NotebookRun::EDIT].should eq("stale")
    end
  end
end
