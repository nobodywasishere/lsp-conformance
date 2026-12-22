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

describe ShowDocument do
  it "advertises headless display and accepts equivalent local URIs, cursors and multiline selections" do
    lifecycle("messages-document-local") do |results, messages|
      messages.first["params"]["capabilities"]["window"]["showDocument"]["support"].as_bool.should be_true
      results[ShowDocument::METHOD].should eq("pass")
      replies = messages.reject(&.["method"]?)
      replies.map(&.["id"]).should eq([0, "0", "cursor", -8])
      model = WireModel.new
      replies.each do |reply|
        model.valid?(ShowDocument::METHOD, "result", reply["result"]).should be_true
        reply["result"]["success"].as_bool.should be_true
      end
      messages.none? { |msg| msg["method"]? == "textDocument/didOpen" }.should be_true
    end
  end

  it "returns success false for external, unknown and undisplayable targets" do
    lifecycle("messages-document-refuse") do |results, messages|
      results[ShowDocument::METHOD].should eq("refused")
      replies = messages.reject(&.["method"]?)
      replies.map(&.["id"]).should eq(MessageServer::DOCUMENTS["refuse"].as_a.map(&.["id"]))
      replies.each { |reply| reply["result"]["success"].as_bool.should be_false }
    end
  end

  it "reports malformed options, URIs and selections even if a later request succeeds" do
    lifecycle("messages-document-invalid") do |results, messages|
      results[ShowDocument::METHOD].should eq("wrong")
      errors = messages.select(&.["error"]?)
      errors.map(&.["id"]).should eq(%w[missing relative escape port external focus partial negative reversed])
      errors.all? { |reply| reply["error"]["code"] == -32602 }.should be_true
      messages.find! { |msg| msg["id"]? == "later" }["result"]["success"].as_bool.should be_true
    end
  end

  it "leaves absence unobserved and rejects invalid IDs without replying to notifications" do
    lifecycle("messages-document-silent") do |results, _|
      results[ShowDocument::METHOD].should eq("unobserved")
    end
    lifecycle("messages-document-envelopes") do |results, messages|
      results[ShowDocument::METHOD].should eq("wrong")
      replies = messages.reject(&.["method"]?)
      replies.size.should eq(1)
      replies.first["id"].raw.should be_nil
      replies.first["error"]["code"].should eq(-32600)
    end
  end
end

describe WindowMessages do
  it "accepts all five message types without echoing notifications or affecting trace results" do
    lifecycle("messages-types") do |results, messages|
      results[WindowMessages::LOG].should eq("pass")
      results[WindowMessages::SHOW].should eq("pass")
      results[WindowMessages::REQUEST].should eq("unobserved")
      results[TraceRun::LOG].should eq("unobserved")
      messages.all?(&.["method"]?).should be_true
    end
  end

  it "dismisses prompts with absent, empty and extended actions and preserves request ID types" do
    lifecycle("messages-actions") do |results, messages|
      caps = messages.first["params"]["capabilities"]["window"]["showMessage"]
      caps["messageActionItem"]["additionalPropertiesSupport"].as_bool.should be_true
      results[WindowMessages::REQUEST].should eq("pass")
      replies = messages.reject(&.["method"]?)
      replies.map(&.["id"]).should eq([0, "0", "choose", -7, "debug"])
      replies.all?(&.["result"].raw.nil?).should be_true
      messages.none? { |msg| msg["method"]? == "workspace/executeCommand" }.should be_true
    end
  end

  it "handles a prompt blocking initialization with the same numeric ID as initialize" do
    lifecycle("messages-early") do |results, messages|
      results[WindowMessages::REQUEST].should eq("pass")
      messages[1]["id"].should eq(messages.first["id"])
      messages[1]["result"].raw.should be_nil
      messages[2]["method"].should eq("initialized")
    end
  end

  it "accepts arbitrary JSON telemetry without exposing the payload or replying" do
    lifecycle("messages-telemetry") do |results, messages|
      results[WindowMessages::TELEMETRY].should eq("pass")
      results.to_json.should_not contain("never report this")
      messages.to_json.should_not contain("never report this")
      messages.all?(&.["method"]?).should be_true
    end
  end

  it "keeps invalid payload evidence after later valid messages and only responds to requests" do
    lifecycle("messages-invalid") do |results, messages|
      WindowMessages::METHODS.each { |method| results[method].should eq("wrong") }
      errors = messages.select(&.["error"]?)
      errors.map(&.["id"].as_s).should eq(%w[missing type list item unnamed])
      errors.all? { |msg| msg["error"]["code"] == -32602 }.should be_true
      messages.select(&.["result"]?).map(&.["id"]).should eq(["later"])
    end
  end

  it "rejects request and notification mixups and does not reflect invalid IDs" do
    lifecycle("messages-envelopes") do |results, messages|
      WindowMessages::METHODS.each { |method| results[method].should eq("wrong") }
      errors = messages.select(&.["error"]?)
      errors.map(&.["id"].raw).should eq([11, 12, 13, nil])
      errors.all? { |msg| msg["error"]["code"] == -32600 }.should be_true
    end
  end

  it "leaves all methods unobserved for a silent server" do
    lifecycle("messages-silent") do |results, _|
      WindowMessages::METHODS.each { |method| results[method].should eq("unobserved") }
    end
  end
end

describe TraceRun do
  it "changes levels in the same session and validates every outgoing notification" do
    lifecycle("trace-levels") do |results, messages|
      messages.first["params"]["trace"].should eq("off")
      changes = messages.select { |msg| msg["method"]? == TraceRun::SET }
      changes.map(&.["params"]["value"]).should eq(%w[messages verbose messages off])
      model = WireModel.new
      changes.each do |msg|
        msg["id"]?.should be_nil
        model.valid?(TraceRun::SET, "params", msg["params"]).should be_true
      end
      results[TraceRun::SET].should eq("pass")
      results[TraceRun::LOG].should eq("pass")
      TraceRun::PHASES.each_key { |phase| results["$/logTrace (#{phase})"].should eq("pass") }
    end
  end

  it "accepts omitted verbose data, in-flight traces and servers without a symbol provider" do
    %w[minimal transition fallback].each do |mode|
      lifecycle("trace-#{mode}") do |results, messages|
        results[TraceRun::LOG].should eq("pass")
        results[TraceRun::SET].should eq("pass")
        if mode == "fallback"
          messages.none? { |msg| msg["method"]? == "workspace/symbol" }.should be_true
        end
      end
    end
  end

  it "does not infer level changes from silence, ordinary logs or one valid trace" do
    %w[silent partial].each do |mode|
      lifecycle("trace-#{mode}") do |results, _|
        results[TraceRun::SET].should eq("unobserved")
        results[TraceRun::LOG].should eq(mode == "silent" ? "unobserved" : "pass")
        results["$/logTrace (messages)"].should eq("unobserved")
      end
    end
  end

  it "rejects emissions while off and verbose fields at either messages phase" do
    %w[initial messages stale disabled].each do |mode|
      lifecycle("trace-#{mode}") do |results, _|
        phase = mode == "stale" ? "downgrade" : mode
        results["$/logTrace (#{phase})"].should eq("wrong")
        results[TraceRun::LOG].should eq("wrong")
        results[TraceRun::SET].should eq(mode == "initial" ? "unobserved" : "wrong")
      end
    end
  end

  it "requires a notification with a string message and optional string detail" do
    %w[missing malformed request].each do |mode|
      lifecycle("trace-#{mode}") do |results, _|
        results[TraceRun::LOG].should eq("wrong")
        results[TraceRun::SET].should eq("wrong")
      end
    end
  end
end

describe WorkProgress do
  it "correlates concurrent numeric and string tokens and accepts in-flight reports after cancel" do
    lifecycle("progress-interleaved") do |results, messages|
      messages.first["params"]["capabilities"]["window"]["workDoneProgress"].as_bool.should be_true
      results[WorkProgress::CREATE].should eq("pass")
      results[WorkProgress::CANCEL].should eq("ended")
      replies = messages.select(&.["result"]?)
      replies.map(&.["id"]).should eq(["create-0", "create-1"])
      replies.all?(&.["result"].raw.nil?).should be_true
      cancels = messages.select { |msg| msg["method"]? == WorkProgress::CANCEL }
      cancels.size.should eq(1)
      cancel = cancels.first
      cancel["id"]?.should be_nil
      cancel["params"]["token"].as_i.should eq(0)
      WireModel.new.valid?(WorkProgress::CANCEL, "params", cancel["params"]).should be_true
      messages.none? { |msg| msg["method"]? == "$/cancelRequest" }.should be_true
    end
  end

  it "accepts completion racing a single cancel without interpreting the final message" do
    lifecycle("progress-race") do |results, messages|
      results[WorkProgress::CREATE].should eq("pass")
      results[WorkProgress::CANCEL].should eq("ended")
      cancels = messages.select { |msg| msg["method"]? == WorkProgress::CANCEL }
      cancels.map(&.["params"]["token"]).should eq(["build"])
    end
  end

  it "accepts minimal begin/end without cancellation and leaves silence unscored" do
    %w[minimal silent].each do |mode|
      lifecycle("progress-#{mode}") do |results, messages|
        results[WorkProgress::CREATE].should eq(mode == "minimal" ? "pass" : "unobserved")
        results[WorkProgress::CANCEL].should eq("unobserved")
        messages.none? { |msg| msg["method"]? == WorkProgress::CANCEL }.should be_true
      end
    end
  end

  it "never attributes another token's completion to the cancelled task" do
    %w[unfinished foreign].each do |mode|
      lifecycle("progress-#{mode}") do |results, messages|
        results[WorkProgress::CREATE].should eq(mode == "foreign" ? "wrong" : "unobserved")
        results[WorkProgress::CANCEL].should eq("unobserved")
        messages.count { |msg| msg["method"]? == WorkProgress::CANCEL }.should eq(1)
      end
    end
  end

  it "rejects reports before begin and after end even when cancellation races" do
    %w[before after].each do |mode|
      lifecycle("progress-#{mode}") do |results, _|
        results[WorkProgress::CREATE].should eq("wrong")
        results[WorkProgress::CANCEL].should eq(mode == "after" ? "wrong" : "unobserved")
      end
    end
  end

  it "returns invalid params for invalid or duplicate tokens" do
    %w[invalid duplicate].each do |mode|
      lifecycle("progress-#{mode}") do |results, messages|
        results[WorkProgress::CREATE].should eq("wrong")
        errors = messages.select(&.["error"]?)
        errors.map(&.["error"]["code"]).should eq([-32602])
        errors.first["id"].should eq(mode == "invalid" ? "create-0" : "create-1")
      end
    end
  end
end

describe TargetRun do
  it "compares identical open buffers across scoped OS and CPU targets with equivalent hover spellings" do
    lifecycle("targets-scoped") do |results, messages|
      results[TargetRun::SUMMARY].should eq("pass")
      opened = messages.select { |msg| msg["method"]? == "textDocument/didOpen" }
      opened.size.should eq(3)
      opened.map(&.["params"]["textDocument"]["text"]).uniq!.size.should eq(1)
      uris = opened.map(&.["params"]["textDocument"]["uri"])
      closed = messages.select { |msg| msg["method"]? == "textDocument/didClose" }
      closed.map(&.["params"]["textDocument"]["uri"]).should eq(uris)
      replies = messages.select(&.["result"]?)
      replies.map(&.["id"]).should eq(uris)
      replies.map(&.["result"][0].as_s).should eq(TargetServer::TARGETS)
      TargetServer::TARGETS.each { |triple| results["textDocument/hover (#{triple})"].should eq("pass") }
    end
  end

  it "accepts parent section pulls, a supported target subset and delayed analysis" do
    %w[parent pair late].each do |mode|
      lifecycle("targets-#{mode}") do |results, messages|
        results[TargetRun::SUMMARY].should eq("pass")
        count = messages.count { |msg| msg["method"]? == "textDocument/hover" }
        count.should be >= {"parent" => 6, "pair" => 4, "late" => 9}[mode]
      end
    end
  end

  it "rechecks the first hover after a lazy pull even if its initial answer happens to match" do
    lifecycle("targets-lazy") do |results, messages|
      results[TargetRun::SUMMARY].should eq("pass")
      hovers = messages.select { |msg| msg["method"]? == "textDocument/hover" }
      hovers.group_by(&.["params"]["textDocument"]["uri"]).each_value do |requests|
        requests.count { |msg| msg["params"] == requests.first["params"] }.should be >= 2
      end
    end
  end

  it "skips comparison without two distinct known targets, hover or open/close support" do
    %w[targets-single targets-blind targets-closed targets-foreign messages-silent].each do |mode|
      lifecycle(mode) do |results, messages|
        results[TargetRun::SUMMARY].should eq("unsupported")
        messages.none? { |msg| msg["method"]?.in?("textDocument/didOpen", "textDocument/hover") }.should be_true
      end
    end
  end

  it "requires evidence of a configuration pull for each scope even when the guessed types match" do
    %w[silent partial].each do |mode|
      lifecycle("targets-#{mode}") do |results, _|
        results[TargetRun::SUMMARY].should eq("unobserved")
        results["textDocument/hover (aarch64-unknown-linux-gnu)"].should eq("unobserved")
      end
    end
  end

  it "detects reuse of the first target for another CPU or OS" do
    lifecycle("targets-leak") do |results, _|
      results[TargetRun::SUMMARY].should eq("wrong")
      results["textDocument/hover (x86_64-unknown-linux-gnu)"].should eq("pass")
      results["textDocument/hover (aarch64-unknown-linux-gnu)"].should eq("wrong")
      results["textDocument/hover (x86_64-apple-macosx12.0)"].should eq("wrong")
    end
  end

  it "distinguishes a dropped union member from a missing hover" do
    lifecycle("targets-subset") { |results, _| results[TargetRun::SUMMARY].should eq("wrong") }
    lifecycle("targets-missing") { |results, _| results[TargetRun::SUMMARY].should eq("missing") }
  end
end

describe ConfigurationRun do
  it "allows delayed reanalysis while retaining the same document version" do
    lifecycle("settings-late") do |results, messages|
      results[ConfigurationRun::CHANGE].should eq("pass")
      target = messages.select do |msg|
        msg["method"]? == "textDocument/hover" && msg["params"]["textDocument"]["uri"].as_s.ends_with?("labels.cr")
      end
      target.size.should be >= 3
    end
  end

  it "answers ordered scoped batches and changes just one document without editing it" do
    lifecycle("settings-scoped") do |results, messages|
      caps = messages.first["params"]["capabilities"]["workspace"]
      caps["configuration"].as_bool.should be_true
      caps["didChangeConfiguration"]["dynamicRegistration"].as_bool.should be_true
      results[WorkspaceSettings::REQUEST].should eq("answered")
      results[ConfigurationRun::CHANGE].should eq("pass")
      results[ConfigurationRun::CONTROL].should eq("pass")
      initial = messages.find! { |msg| msg["id"]? == "initial" }["result"]
      initial.should eq(JSON.parse(%([null,[],{"compileFlags":[]},[],{"crystalFixture":{"compileFlags":[]}},[]])))
      after = messages.find! { |msg| msg["id"]? == "updated" }["result"]
      flags = ["fixture_labels"]
      after.should eq(JSON.parse([nil, flags, {compileFlags: [] of String}, [] of String,
                                  {crystalFixture: {compileFlags: flags}}, flags].to_json))

      changes = messages.select { |msg| msg["method"]? == ConfigurationRun::CHANGE }
      changes.size.should eq(1)
      changes.first["params"]["settings"].raw.should be_nil
      model = WireModel.new
      model.valid?(ConfigurationRun::CHANGE, "params", changes.first["params"]).should be_true
      model.valid?(WorkspaceSettings::REQUEST, "result", after).should be_true
      messages.none? { |msg| msg["method"]? == "textDocument/didChange" }.should be_true
    end
  end

  it "accepts section lists and unfiltered subscriptions" do
    %w[list all].each do |mode|
      lifecycle("settings-#{mode}") do |results, _|
        results[ConfigurationRun::CHANGE].should eq("pass")
        results[ConfigurationRun::CONTROL].should eq("pass")
      end
    end
  end

  it "keeps an observed wrong hover when a retry times out and distinguishes complete silence" do
    lifecycle("settings-retry-timeout") do |results, messages|
      results[ConfigurationRun::CHANGE].should eq("wrong")
      probes = messages.count do |msg|
        msg["method"]? == "textDocument/hover" && msg["params"]["textDocument"]["uri"].as_s.ends_with?("labels.cr")
      end
      probes.should be >= 3
    end

    lifecycle("settings-no-reply") do |results, _|
      results[ConfigurationRun::CHANGE].should eq("timeout")
    end
  end

  it "separates stale cached and ignored changes, wrong types and scope leakage" do
    %w[stale ignored wrong leak].each do |mode|
      lifecycle("settings-#{mode}") do |results, _|
        expected = {"leak" => "pass", "wrong" => "wrong"}.fetch(mode, "stale")
        results[ConfigurationRun::CHANGE].should eq(expected)
        control = {"leak" => "wrong", "ignored" => "unobserved"}.fetch(mode, "pass")
        results[ConfigurationRun::CONTROL].should eq(control)
      end
    end
  end

  it "gates notifications on matching active registrations while answering independent pulls" do
    %w[pull-only revoke foreign invalid].each do |mode|
      lifecycle("settings-#{mode}") do |results, messages|
        results[WorkspaceSettings::REQUEST].should eq("answered")
        results[ConfigurationRun::CHANGE].should eq("unsupported")
        messages.none? { |msg| msg["method"]? == ConfigurationRun::CHANGE }.should be_true
        if mode == "invalid"
          results[Registrations::REGISTER].should eq("rejected")
        end
      end
    end
  end

  it "requires observable settings and a verified original type and rejects malformed batches" do
    %w[blind silent no-baseline malformed].each do |mode|
      lifecycle("settings-#{mode}") do |results, messages|
        results[ConfigurationRun::CHANGE].should eq("unobserved")
        if mode == "malformed"
          results[WorkspaceSettings::REQUEST].should eq("rejected")
          messages.find! { |msg| msg["id"]? == "initial" }["error"]["code"].should eq(-32602)
        end
      end
    end
  end
end

describe ContentRun do
  it "checks virtual snapshots for static and dynamically registered schemes" do
    %w[static dynamic].each do |mode|
      lifecycle("content-#{mode}") do |results, messages|
        results[ContentRun::REQUEST].should eq("pass")
        results[ContentRun::REFRESH].should eq("pass")
        caps = messages.first["params"]["capabilities"]["workspace"]
        caps["textDocumentContent"]["dynamicRegistration"].as_bool.should be_true
        requests = messages.select { |msg| msg["method"]? == ContentRun::REQUEST }
        requests.size.should eq(2)
        model = WireModel.new
        requests.each do |msg|
          model.valid?(ContentRun::REQUEST, "params", msg["params"]).should be_true
          msg["params"]["uri"].should eq("crystal-fixture://workspace/Stock%20%F0%9F%92%8E.cr")
        end
        reply = messages.find! { |msg| msg["id"]? == 93 && msg["result"]? }
        reply["result"].raw.should be_nil
        messages.index!(reply).should be < messages.index!(requests.last)
      end
    end
  end

  it "separates old content, incorrect replacements and malformed responses" do
    %w[stale wrong malformed].each do |mode|
      lifecycle("content-#{mode}") do |results, _|
        results[ContentRun::REQUEST].should eq("pass")
        results[ContentRun::REFRESH].should eq(mode == "stale" ? "stale" : "wrong")
      end
    end
  end

  it "requires a baseline and a matching post-change request from an active provider" do
    %w[early silent foreign invalid notification revoke bad-baseline].each do |mode|
      lifecycle("content-#{mode}") do |results, messages|
        results[ContentRun::REQUEST].should eq(mode == "bad-baseline" ? "wrong" : "pass")
        results[ContentRun::REFRESH].should eq("unobserved")
        messages.count { |msg| msg["method"]? == ContentRun::REQUEST }.should eq(1)
        if mode == "invalid"
          messages.find! { |msg| msg["id"]? == 93 }["error"]["code"].should eq(-32602)
        end
      end
    end
  end

  it "never requests unrelated schemes or treats different documents as equivalent" do
    lifecycle("content-other") do |results, messages|
      results[ContentRun::REQUEST].should eq("unsupported")
      results[ContentRun::REFRESH].should eq("unsupported")
      messages.none? { |msg| msg["method"]? == ContentRun::REQUEST }.should be_true
    end
    uri = ContentRun::VIRTUAL
    [uri.sub("Stock", "stock"), uri.sub("workspace", "elsewhere"), uri.sub("%20", "+"),
     uri.sub("%20", "%2F"), "#{uri}#other"].each do |other|
      ContentRun.matches?(other).should be_false
    end
  end
end

describe RefreshRun do
  it "acknowledges callbacks, coalesces duplicates and requests updated results after a real edit" do
    lifecycle("refresh-fresh") do |results, messages|
      workspace = messages.first["params"]["capabilities"]["workspace"]
      %w[diagnostics codeLens inlayHint semanticTokens foldingRange inlineValue].each do |name|
        workspace[name]["refreshSupport"].as_bool.should be_true
      end
      RefreshServer::METHODS.each { |key| results[key].should eq("pass") }
      replies = messages.select(&.["result"]?)
      replies.map(&.["id"]).should eq([0, 1, 2, 3, "duplicate"])
      replies.all?(&.["result"].raw.nil?).should be_true
      methods = messages.compact_map(&.["method"]?.try(&.as_s))
      methods.should_not contain("workspace/executeCommand")
      methods.count("codeLens/resolve").should eq(2)
      pulls = messages.select { |msg| msg["method"]? == "textDocument/diagnostic" }
      pulls.size.should eq(2)
      pulls[1]["params"]["previousResultId"].should eq("original")
      edit = messages.find! { |msg| msg["method"]? == "textDocument/didChange" }["params"]["contentChanges"][0]
      before = RefreshRun.fixture("before").text
      change = JSON::Any.new({"newText" => edit["text"], "range" => edit["range"]})
      TextEdits.apply(before, [change]).should eq(RefreshRun.fixture("after").text)
    end
  end

  it "accepts full sync and handles another refresh during an outstanding provider request" do
    lifecycle("refresh-full") do |results, messages|
      RefreshServer::METHODS.each { |key| results[key].should eq("pass") }
      edit = messages.find! { |msg| msg["method"]? == "textDocument/didChange" }["params"]["contentChanges"][0]
      edit["range"]?.should be_nil
    end
    lifecycle("refresh-nested") do |results, messages|
      results["workspace/diagnostic/refresh"].should eq("pass")
      results["workspace/codeLens/refresh"].should eq("pass")
      results["workspace/inlayHint/refresh"].should eq("unobserved")
      messages.select(&.["result"]?).map(&.["id"]).should eq([0, "nested"])
    end
  end

  it "distinguishes stale data and failed re-queries from successful acknowledgement" do
    lifecycle("refresh-stale") do |results, _|
      RefreshServer::METHODS.each { |key| results[key].should eq("stale") }
    end
    lifecycle("refresh-missing") do |results, _|
      results["workspace/diagnostic/refresh"].should eq("rpc-error")
      RefreshServer::METHODS.skip(1).each { |key| results[key].should eq("missing") }
    end
  end

  it "ignores early callbacks, silence and notifications without request IDs" do
    %w[early silent notification].each do |mode|
      lifecycle("refresh-#{mode}") do |results, messages|
        RefreshServer::METHODS.each { |key| results[key].should eq("unobserved") }
        messages.count { |msg| msg["method"]? == "textDocument/diagnostic" }.should eq(1)
        messages.count(&.["result"]?).should eq(mode == "early" ? 1 : 0)
      end
    end
  end

  it "gates fresh requests on sync and each corresponding provider" do
    lifecycle("refresh-no-sync") do |results, messages|
      RefreshServer::METHODS.each { |key| results[key].should eq("unsupported") }
      messages.none? { |msg| msg["method"]? == "textDocument/didOpen" }.should be_true
    end
    lifecycle("refresh-single") do |results, messages|
      results["workspace/diagnostic/refresh"].should eq("pass")
      RefreshServer::METHODS.skip(1).each { |key| results[key].should eq("unsupported") }
      messages.none? { |msg| msg["method"]? == "textDocument/codeLens" }.should be_true
    end
  end

  it "uses range-only token providers and requires a verified baseline before crediting a change" do
    lifecycle("refresh-range") do |results, messages|
      results["workspace/semanticTokens/refresh"].should eq("pass")
      requests = messages.select { |msg| msg["method"]? == "textDocument/semanticTokens/range" }
      requests.map(&.["params"]["range"]["start"]["line"].as_i).should eq([2, 2])
      messages.none? { |msg| msg["method"]? == "textDocument/semanticTokens/full" }.should be_true
    end
    lifecycle("refresh-no-baseline") do |results, messages|
      RefreshServer::METHODS.each { |key| results[key].should eq("unobserved") }
      messages.count { |msg| msg["method"]? == "textDocument/diagnostic" }.should eq(2)
    end
  end
end

describe "Folding range and inline value refresh" do
  it "checks a longer block and a moved local using updated UTF-16 stopped locations" do
    lifecycle("refresh-values-lookup") do |results, messages|
      results[ValueRefreshServer::FOLD].should eq("pass")
      results[ValueRefreshServer::VALUE].should eq("pass")
      replies = messages.select(&.["result"]?)
      replies.map(&.["id"]).should eq(["value", 73])
      replies.all?(&.["result"].raw.nil?).should be_true
      model = WireModel.new
      requests = messages.select { |msg| msg["method"]?.in?("textDocument/foldingRange", "textDocument/inlineValue") }
      requests.size.should eq(4)
      requests.each do |msg|
        model.valid?(msg["method"].as_s, "params", msg["params"]).should be_true
      end

      values = requests.select { |msg| msg["method"] == "textDocument/inlineValue" }
      locations = values.map(&.["params"]["context"]["stoppedLocation"])
      locations.map(&.["start"]["line"].as_i).should eq([3, 5])
      locations.map(&.["start"]["character"].as_i).should eq([13, 13])
      locations.map(&.["end"]["character"].as_i).should eq([18, 18])
    end
  end

  it "accepts both fold endings and equivalent rendered values and expressions" do
    %w[full expr].each do |mode|
      lifecycle("refresh-values-#{mode}") do |results, _|
        results[ValueRefreshServer::FOLD].should eq("pass")
        results[ValueRefreshServer::VALUE].should eq("pass")
      end
    end
  end

  it "detects retained old values and conflicting folds alongside correct new entries" do
    {"stale" => "stale", "mixed" => "wrong"}.each do |mode, fold|
      lifecycle("refresh-values-#{mode}") do |results, _|
        results[ValueRefreshServer::FOLD].should eq(fold)
        results[ValueRefreshServer::VALUE].should eq("stale")
      end
    end
  end

  it "distinguishes incorrect answers, empty responses and absent callbacks" do
    {"wrong" => "wrong", "empty" => "missing", "silent" => "unobserved"}.each do |mode, status|
      lifecycle("refresh-values-#{mode}") do |results, _|
        results[ValueRefreshServer::FOLD].should eq(status)
        results[ValueRefreshServer::VALUE].should eq(status)
      end
    end
  end

  it "only polls the enabled provider even when both callbacks arrive" do
    lifecycle("refresh-values-fold-only") do |results, messages|
      results[ValueRefreshServer::VALUE].should eq("unsupported")
      results[ValueRefreshServer::FOLD].should eq("pass")
      messages.none? { |msg| msg["method"]? == "textDocument/inlineValue" }.should be_true
    end
    lifecycle("refresh-values-value-only") do |results, messages|
      results[ValueRefreshServer::FOLD].should eq("unsupported")
      results[ValueRefreshServer::VALUE].should eq("pass")
      messages.none? { |msg| msg["method"]? == "textDocument/foldingRange" }.should be_true
    end
  end
end

describe FolderRun do
  it "indexes a second root, answers folder queries in each phase and preserves the initial root" do
    lifecycle("folders-id") do |results, messages|
      [FolderRun::ADD, FolderRun::BOTH, FolderRun::REMOVE, FolderRun::KEEP].each do |key|
        results[key].should eq("pass")
      end
      results["workspace/workspaceFolders"].should eq("answered")
      init = messages.first["params"]
      init["capabilities"]["workspace"]["workspaceFolders"].as_bool.should be_true
      events = messages.select { |msg| msg["method"]? == Registrations::FOLDERS }
      events.size.should eq(2)
      model = WireModel.new
      events.each { |msg| model.valid?(Registrations::FOLDERS, "params", msg["params"]).should be_true }
      add, remove = events.map(&.["params"]["event"])
      add["removed"].as_a.should be_empty
      remove["added"].as_a.should be_empty
      remove["removed"].should eq(add["added"])
      second = add["added"][0]["uri"].as_s
      second.should contain("%20")
      second.should_not start_with(init["rootUri"].as_s + "/")
      replies = messages.select(&.["result"]?)
      replies.map(&.["id"].as_s).should eq(%w[initial added removed])
      replies.map(&.["result"].as_a).should eq([init["workspaceFolders"].as_a,
                                                init["workspaceFolders"].as_a + add["added"].as_a, init["workspaceFolders"].as_a])
      File.exists?(URI.decode(URI.parse(second).path)).should be_false
    end
  end

  it "honors dynamically requested events and revocation of an initialization registration ID" do
    lifecycle("folders-dynamic") do |results, _|
      results[Registrations::REGISTER].should eq("accepted")
      results[FolderRun::ADD].should eq("pass")
      results[FolderRun::REMOVE].should eq("pass")
    end
    lifecycle("folders-revoke") do |results, messages|
      results[Registrations::UNREGISTER].should eq("accepted")
      results[FolderRun::REMOVE].should eq("unsupported")
      messages.count { |msg| msg["method"]? == Registrations::FOLDERS }.should eq(1)
    end
  end

  it "distinguishes stale removed entries from dropping the retained root" do
    lifecycle("folders-stale") do |results, _|
      results[FolderRun::REMOVE].should eq("stale")
      results[FolderRun::KEEP].should eq("pass")
    end
    lifecycle("folders-clear") do |results, _|
      results[FolderRun::REMOVE].should eq("pass")
      results[FolderRun::KEEP].should eq("missing")
    end
    lifecycle("folders-replace") do |results, _|
      results[FolderRun::ADD].should eq("pass")
      results[FolderRun::BOTH].should eq("missing")
    end
  end

  it "requires discovery before crediting eviction and does not assume symbol support" do
    lifecycle("folders-ignored") do |results, _|
      results[FolderRun::ADD].should eq("missing")
      results[FolderRun::REMOVE].should eq("unobserved")
    end
    lifecycle("folders-blind") do |results, messages|
      results[FolderRun::ADD].should eq("unobserved")
      results[FolderRun::REMOVE].should eq("unobserved")
      messages.none? { |msg| msg["method"]? == "workspace/symbol" }.should be_true
      messages.count { |msg| msg["method"]? == Registrations::FOLDERS }.should eq(2)
    end
  end

  it "skips notifications without both workspace support and a subscription" do
    %w[off unsupported].each do |mode|
      lifecycle("folders-#{mode}") do |results, messages|
        results[FolderRun::ADD].should eq("unsupported")
        messages.none? { |msg| msg["method"]? == Registrations::FOLDERS }.should be_true
      end
    end
  end
end

describe LifecycleRun do
  it "uses registered watchers without attributing their results to file operation providers" do
    lifecycle("watch") do |results, messages|
      results["workspace/didCreateFiles"].should eq("unsupported")
      %w[create rename delete].each do |kind|
        results["workspace/didChangeWatchedFiles (#{kind})"].should eq("pass")
      end
      events = messages.select { |msg| msg["method"]? == Registrations::WATCH }
      events.map(&.["params"]["changes"].as_a.map(&.["type"].as_i)).should eq([[1], [3, 1], [3]])
    end
  end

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

  it "only probes tracing and advertised symbols without lifecycle registrations" do
    lifecycle("silent") do |results, messages|
      results[Registrations::REGISTER].should eq("unobserved")
      results["workspace/didDeleteFiles"].should eq("unsupported")
      methods = messages.compact_map(&.["method"]?.try(&.as_s))
      (methods - [TraceRun::SET, "workspace/symbol"]).should eq(%w[initialize initialized shutdown exit])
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
