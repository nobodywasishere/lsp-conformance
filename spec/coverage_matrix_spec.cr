require "spec"
require "../tools/coverage_matrix"

describe CoverageMatrix do
  it "keeps the checked-in matrix synchronized with fixtures and the protocol model" do
    CoverageMatrix.new.render.should eq(File.read(CoverageMatrix::OUTPUT))
  end

  it "lists each reference page once and distinguishes gaps from examples" do
    rows = File.read_lines(CoverageMatrix::PAGES).map(&.split(' ', 3))
    rows.size.should eq(115)
    rows.map(&.first).uniq!.size.should eq(rows.size)
    rows.all? { |row| row.size == 3 && !row.last.empty? }.should be_true
    matrix = CoverageMatrix.new.render
    matrix.should contain("[flow/postfix](fixtures/language/flow/postfix.cr) | Postfix if and unless")
    matrix.should contain("[projects/file_privacy/main](fixtures/projects/file_privacy/main.cr) | File-local classes")
    matrix.should contain("[protocol/targets/conditional](protocol/targets/conditional.cr) | Compiler-verified OS and CPU")
    matrix.should contain("| `workspace/configuration` | request | 0 | 0 | Lifecycle: scoped settings |")
    matrix.should contain("| `workspace/didChangeConfiguration` | notification | 0 | 0 | Lifecycle: scoped settings |")
    matrix.should contain("| `window/showDocument` | request | 0 | 0 | Lifecycle: document display |")
    matrix.should contain("| `workspace/applyEdit` | request | 0 | 0 | Lifecycle: workspace edits |")
    matrix.should contain("| `workspace/executeCommand` | request | 0 | 0 | Mock only: allowlisted commands |")
    matrix.should contain("| `window/workDoneProgress/create` | request | 0 | 0 | Lifecycle: work done |")
    matrix.should contain("| `window/workDoneProgress/cancel` | notification | 0 | 0 | Lifecycle: work done |")
    matrix.should contain("| `$/setTrace` | notification | 0 | 0 | Lifecycle: trace levels |")
    matrix.should contain("| `$/logTrace` | notification | 0 | 0 | Lifecycle: trace levels |")
    matrix.should contain("| `window/showMessageRequest` | request | 0 | 0 | Lifecycle: messages and telemetry |")
    %w[window/logMessage window/showMessage telemetry/event].each do |method|
      matrix.should contain("| `#{method}` | notification | 0 | 0 | Lifecycle: messages and telemetry |")
    end
    matrix.should contain("| `workspace/textDocumentContent` | request | 0 | 0 | Lifecycle: virtual document |")
  end

  it "indexes each file and distinguishes baseline assertions from edit expectations" do
    inventory = CoverageMatrix.new.render.partition("## Language examples by editor feature").last
    files = Project.load_all.flat_map(&.files)
    inventory.lines.count(&.starts_with?("| [")).should eq(files.size)
    inventory.should contain("| [errors/ambiguous_cast](fixtures/errors/ambiguous_cast.cr) | `diagnostic` | `diagnostic.noErrors` |")
    inventory.should contain("| [recovery/string](fixtures/recovery/string.cr) | `signatureHelp.includes` | `signatureHelp.includes` |")
  end

  it "exercises every scored method in language, project, error or recovery examples" do
    files = Project.load_all.flat_map(&.files)
    examples = files.select { |file| file.path.split('/')[1].in?("language", "projects", "errors", "recovery") }
    all = files.flat_map(&.checks).map(&.feature).uniq!
    exercised = examples.flat_map(&.checks).map(&.feature).uniq!
    (all - exercised).should be_empty
  end

  it "rejects a different edition or incomplete reference navigation" do
    matrix = CoverageMatrix.new
    expect_raises(Exception, /1.22/) { matrix.verify_reference("release/1.21") }
    html = %(crystal-book/edit/release/1.22/docs/syntax_and_semantics/<a href="unsafe.html" class="md-nav__link">)
    expect_raises(Exception, /navigation differs/) { matrix.verify_reference(html) }
  end
end
