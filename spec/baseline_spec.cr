require "spec"
require "../tools/baseline"

private def sample_runs
  (1..3).map do |index|
    edit = {location: "a.cr:1 hover", first_status: "stale", attempts: 2, correct_ms: 30.0}
    undo = {location: "a.cr:1 hover (undo)", first_status: "pass", attempts: 1, correct_ms: 1.0}
    marker = {path: "a.cr", line: 0, character: 0, assertion: "hover.type", expected: "Int32",
              status: index == 2 ? "missing" : "pass"}
    JSON.parse({
      schema: 1, mode: "check", failed: false,
      environment: {started_at: index.to_s, revision: "abc", fixtures: "def", dirty: false},
      servers: {mock: {command: ["mock"], sha256: "0" * 64}},
      sessions: [{server: "mock", workspace: "", server_info: nil, assertions: [marker], edits: [edit, undo]}],
    }.to_json)
  end
end

private def snapshot(runs)
  file = Fixture.new("a.cr", "1\n# @0 hover.type: Int32\n# @0 edit: true\n# @0 after.hover.type: Bool")
  Baseline.new(runs, [Project.new("", [file])], {"mock" => ["mock"]}).render
end

describe Baseline do
  it "retains changes, recoveries, skipped edits and absent undo observations" do
    runs = sample_runs
    edits = runs.last["sessions"][0]["edits"].as_a
    edits.pop
    edits[0] = JSON.parse(%({"location":"a.cr:1 hover","first_status":"unsupported","attempts":0,"correct_ms":null}))

    rows = snapshot(runs).lines.map { |line| JSON.parse(line) }
    rows[0]["started_at"].should eq(["1", "2", "3"])
    rows[1]["results"]["mock"].should eq(["pass", "missing", "pass"])
    rows[2]["results"]["mock"].should eq(["stale then pass", "stale then pass", "skipped: unsupported"])
    rows[3]["results"]["mock"].should eq(["pass", "pass", nil])
  end

  it "requires separate, clean, successful runs with matching binaries" do
    runs = sample_runs
    expect_raises(Exception, /three/) { snapshot(runs.first(2)) }
    expect_raises(Exception, /Duplicate/) { snapshot(runs + [runs.first]) }
    runs.last["environment"].as_h["dirty"] = JSON::Any.new(true)
    expect_raises(Exception, /clean/) { snapshot(runs) }

    runs = sample_runs
    runs.last["servers"]["mock"].as_h["sha256"] = JSON::Any.new("1" * 64)
    expect_raises(Exception, /binary/) { snapshot(runs) }

    runs = sample_runs
    runs.last.as_h["failed"] = JSON::Any.new(true)
    expect_raises(Exception, /successful/) { snapshot(runs) }
  end

  it "rejects incomplete workspaces, changed markers, duplicates and missing undos" do
    runs = sample_runs
    runs.last["sessions"].as_a.clear
    expect_raises(Exception, /workspace/) { snapshot(runs) }

    runs = sample_runs
    markers = runs.first["sessions"][0]["assertions"].as_a
    markers << markers.first
    expect_raises(Exception, /Duplicate/) { snapshot(runs) }
    markers.pop
    markers.first.as_h["expected"] = JSON::Any.new("String")
    expect_raises(Exception, /Missing marker/) { snapshot(runs) }

    runs = sample_runs
    runs.first["sessions"][0]["edits"].as_a.pop
    expect_raises(Exception, /Missing undo/) { snapshot(runs) }
  end
end
