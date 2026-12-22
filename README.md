# Crystal LSP conformance

Run the same annotated Crystal files against language servers over stdio.
The suite scores 42 baseline LSP methods across Crystal language examples,
editor operations and unsaved changes. See [coverage](COVERAGE.md) for
the specification references, fixture map and limits of the scores.
It uses only the Crystal standard library (tested with Crystal 1.22.3 on macOS).

From the repository root:

```sh
crystal run src/main.cr                       # all installed LSP servers
crystal run src/main.cr -- microlite lattice  # selected servers
crystal run src/main.cr -- crystal            # compiler tools only
crystal run src/main.cr -- --check crystal lattice # compare fixtures side by side
crystal run src/main.cr -- --check            # skip the 32 timing rounds
crystal run src/main.cr -- --behavior         # opening, replay and edit history
crystal run src/main.cr -- --wire -v          # independent protocol shape checks
crystal run src/main.cr -- --compliance       # message order, errors, negotiation and shutdown
crystal run src/main.cr -- --lifecycle        # in-memory edits, callbacks, progress and workspace events
crystal run src/main.cr -- -v microlite       # workspace and assertion details
crystal run src/main.cr -- --server-logs liger # show prefixed server logs
crystal run src/main.cr -- --validate         # fixtures only, no server
crystal run src/main.cr -- -v --validate      # counts by LSP method
crystal run tools/verify_language.cr          # compiler-check inferred types, edits and cross-target examples
crystal run tools/verify_errors.cr            # check diagnostic lines and compile each repaired example
crystal run tools/verify_language.cr -- --targets-only # only the three cross-target builds
crystal run tools/verify_language.cr -- --privacy-only # file-local visibility across require
crystal run tools/update_matrix.cr            # rebuild the coverage matrix
crystal spec                                 # test the harness
```

`servers.json` maps names to executable and argument arrays. Add binaries
to `PATH` or use absolute paths in the config. For sibling checkouts:

```sh
PATH="$PWD/../liger/bin:$PWD/../crystalline/bin:$PATH" crystal run src/main.cr
```

Only run trusted servers and fixtures: language servers may execute code.
Each standalone fixture and each project under `fixtures/projects/` gets its
own server process and fresh temporary workspace, so no fixture's
declarations can answer for another. `--check` runs four sessions at a time.
Change that with `--jobs N`. Timed runs always use one at a time.
Server stderr is discarded by default. `--server-logs` forwards it to stderr
with a prefix such as `[liger]`, independently of `--verbose`. Harness errors
remain visible in both modes. Missing executables are skipped by default.
An explicitly requested missing server, a failed session, or no completed
runs gives a nonzero exit code. Failed expectations are reported without
failing the command. A request without a reply for 10 seconds counts as
**unanswered** and the session continues. The client repeats a request up to
twice if the server replies `ContentModified` or `ServerCancelled`. After three such requests in a row,
or when the connection breaks, the session fails: its remaining supported
checks count as unanswered and its earlier answers are kept. `--check` still runs semantic edits
and undos but omits the warm and line-shift phases and their table.

The method table pools workspaces per server, including in verbose mode.
Each cell shows passes divided by tested assertions (pass, partial, wrong,
missing or unanswered).
Unsupported checks appear separately. Compare rows to see performance on
less frequent operations without letting the many hover examples dominate.
When advertised and needed, `documentLink/resolve`, `codeLens/resolve`,
`completionItem/resolve`, `workspaceSymbol/resolve` and `inlayHint/resolve`
get additional rows for actual baseline follow-ups.
The overall score counts each fixture marker once, whether the response
arrives complete or needs resolution.

The [fixture inventory](MATRIX.md#language-examples-by-editor-feature) lists
the assertions exercised by each example before and after an edit. See
[comparing servers](COVERAGE.md#comparing-servers) for how to interpret
optional features and incomplete programs.

## Startup and consistency

Run this separately from the functional score and timing rounds.

```sh
crystal run src/main.cr -- --behavior microlite lattice
crystal run src/main.cr -- --behavior --replay-delay 5000
```

* Compare `opening/` with `replay/` for the same query. The client sends
  up to eight independent requests together just after opening the files.
  Each time measures milliseconds from the start of the group until the
  client observes that reply, including any queueing. The group shares a
  ten-second deadline. If a callback exhausts that deadline, completed
  replies keep their timings and outstanding queries show `timeout`.
  A blocked write can close the pipe. In that case the runner prints
  the partial results and reports a failed session.
* Compare `edited/` (unsaved changes) with `fresh/` (identical edited text
  on disk in a new workspace and process). An `edited-only-miss` in
  `history/` flags a possible stale answer. `fresh-only-miss` flags the
  reverse. `both-missed` means neither answer met the expectation.
  The comparison requires a passing replay, settled waits and two
  assessable answers. Otherwise it is `unobserved`. Check `undo/` separately.
* `navigation/` checks cursor positions and follows a correct definition
  back to its references. `equivalent/` compares three spellings of a
  nilable call. Consistency requires each answer to meet its expectation.
  Identical failures count as `all-missed`.
* After a valid rename, the client applies the returned edits in memory
  and checks definition, references and hover on the longer name. It also
  repeats those queries after inserting a comment, even if rename failed.

`--replay-delay` sets the minimum wait in milliseconds before replay,
edited, undo and fresh queries (default 3000). The client allows up to
ten additional seconds for outstanding work reported through LSP progress.
`settled` means the wait elapsed with no known work pending. Servers can
index silently. A `progress-timeout` still leaves the individual results
visible. Use the same delay when comparing runs.

## Protocol compliance

Run this for the rules LSP and JSON-RPC state outright. No check depends on
Crystal's semantics or on taste.

```sh
crystal run src/main.cr -- --compliance microlite clear-ls
```

Each check prints `pass`, `wrong`, `unanswered` (no reply in five seconds),
`disconnected`, `unsupported` or `unobserved`. The last line counts passes
over the checks that could be tested. An `unobserved` answer was empty, so
its form is unknown.

- **Order:** a request before `initialize` gets `ServerNotInitialized`
  (-32002), a second `initialize` is refused, and a request after `shutdown`
  gets `InvalidRequest` (-32600).
- **Errors:** an unknown request gets `MethodNotFound` (-32601), an unknown
  `$/` notification is ignored, a request without its required parameters is
  refused, and a string request ID comes back unchanged.
- **Synchronization:** two changes in one notification apply in order, with
  columns in UTF-16 units after an emoji.
- **Negotiation:** a client that declares no capabilities gets UTF-16
  positions, `Location` instead of `LocationLink`, flat symbols, and parameter
  labels as text instead of offsets.
- **Exit:** the server replies `null` to `shutdown` and exits with code 0
  after it, or with code 1 if `exit` arrives first.

`--wire` checks the shape of every response, and `--lifecycle` covers optional
requests and events.

## Reproducing a functional baseline

[Baseline v1](baselines/v1.md) records individual observations for the five
configured language servers. Use the runner revision linked there to
repeat that snapshot. The current suite includes additional fixtures,
so its totals have different denominators.

From a clean checkout with every executable
on `PATH`, keep build products and exports outside the checkout.

```sh
out=$(mktemp -d)
crystal build src/main.cr -o "$out/check"
for run in 1 2 3; do
  "$out/check" --check --json "$out/$run.json" \
    microlite lattice liger crystalline clear-ls || exit 1
done
crystal run tools/freeze_baseline.cr -- "$out/1.json" "$out/2.json" "$out/3.json" > "$out/results.jsonl"
```

`--json PATH` writes a new file for an LSP-only `--check` run. It records
the checkout revision and fixture tree at startup, toolchain, platform,
configured commands, executable SHA-256 hashes, server-reported identities,
workspace metrics, marker results, method counts and semantic edit samples.
A missing executable has a null hash. A failed session sets `failed` and
keeps the answers it gave. Check commands and server metadata before sharing
exports. They may contain local paths or configuration details.

The freeze tool requires at least three distinct successful runs with
matching clean revisions, environments, server configurations and binaries.
It checks workspace and assertion coverage against the current fixtures.
The first JSON line holds provenance. Each remaining line contains a
`check` and a `results` map keyed by server name.

* Marker keys are `[path, line, character, assertion, expected]` using
  zero-based LSP lines and UTF-16 character offsets.
* Edit keys use the report's one-based locations. An absent undo is
  `null`. Skipped checks, failures and recoveries have distinct labels.
* A scalar means all runs agreed. Arrays retain observations in input order.
  The snapshot omits timing and resource samples. Keep the original exports
  for those measurements.

## Crystal compiler as a fixture tester

Pass `crystal` explicitly, on its own or alongside any server names.
The `crystal` entry in [servers.json](servers.json) selects the compiler
executable. The default run skips it because several hundred fresh compiler
processes can take a few minutes. Use `-v` to see individual answers.

| Fixture checks | Compiler input |
|---|---|
| `hover.type` | `crystal tool context` at the marked identifier or simple receiver call |
| `definition`, `declaration` | `crystal tool implementations` at the call or path |
| `prepareTypeHierarchy`, `supertypes`, `subtypes` | `crystal tool hierarchy` filtered to the marked class |
| `diagnostic` | `crystal build --no-codegen` on the marked document |
| `formatting` | `crystal tool format -` on the complete buffer |

The same matcher scores compiler and LSP answers. The compiler's
`implementations` command follows a call to its targets. LSP
`implementation` asks for implementations of a declaration and stays
unsupported. Other unsupported operations include completion, rename,
related, workspace and push diagnostics, and range formatting.

Each invocation uses the marked file as the entry point in a temporary
workspace. Required files are present alongside it. A query on a library
file may lack specializations that only a calling program would instantiate.
A successful lookup without a matching binding counts as missing. When
specializations disagree, or invalid source prevents a semantic query,
the result is unobserved. The tool can report a broader type than Crystal
infers at a specific expression. Use `tools/verify_language.cr` to check
the fixture's type expectations independently.

For supported semantic edits the runner writes the changed source in that
workspace, queries it, restores the original and queries again. The compiler
table counts both directions separately and skips unsupported scenarios
once. These checks measure answers on fresh snapshots. The compiler has no
persistent session, so the runner omits startup, memory, warm-query,
line-shift and freshness measurements. Use `--wire` and `--lifecycle` with
LSP servers only.

## Add a check

Add a `.cr` file under `fixtures/`. Place a caret under the character to
query. Use `# @0` to point at the first column, where the `#` would get
in the way. Consecutive markers refer to the same source line.

```crystal
answer = 42
# @0 label: declaration
puts answer
#    ^ label: usage
#    ^ hover.type: Int32
#    ^ definition: declaration
#    ^ references: declaration, usage
#    ^ rename: result -> declaration, usage
```

Count Unicode code points, using spaces for alignment. The runner converts
columns to UTF-16 offsets. Marker lines become blank lines before the server
reads the file. Avoid autoformatting fixtures: moving a caret changes the test.
Use `label` at the start of an identifier to name a location. Labels can be
declared after their uses. They replace numeric definition line numbers.

### Assertions

| Marker body | Expected response |
|---|---|
| `hover.type: Int32` | Exact type from a bare type, `name : Type`, or a declared or inferred method return |
| `hover.signature: def seats : Int32` | First code fence or first line, with equivalent method notation normalized |
| `hover.documentation: Seats available` | Substring in the documentation after the signature (`hover.docs` is shorthand) |
| `hover.equals: x : Int32` | Exact trimmed hover contents |
| `hover.includes: seats` | Literal substring anywhere in the hover (`hover` is shorthand) |
| `hover.excludes: Nil` | Substring absent from a nonempty hover |
| `definition: method` | Exact set of target labels |
| `references: declaration, usage` | Exact set of locations, including the declaration |
| `completion.includes: size, empty?` | Both completion labels appear, without methods of unrelated types |
| `completion.documentation: tracking_number -> parcel tracking number` | The named completion documents this phrase |
| `completion.excludes: secret` | No item has that label |
| `completion.visible: parcel_summary -> parcel_secret, parcel_expand` | The public name appears and neither hidden name appears in the same response |
| `definition.empty: true` | Null or empty result |
| `rename: total -> declaration, usage` | Replace exactly the two labeled identifiers with `total` |
| `declaration: method` | Declaration locations |
| `typeDefinition: klass` | Type definition locations for the expression |
| `implementation: derived \| derived, leaf` | One of these exact sets of labels, with or without the queried declaration |
| `documentHighlight: binding, use` | Exact identifier spans in this file |
| `prepareRename: use` | Exact identifier range, placeholder range or matching client default word |
| `selectionRange: use` | Nested selection chain contains this identifier span |
| `foldingRange: finish` | Fold starts on the cursor line and ends at the label; a closing `end` can remain visible. No other fold starts there |
| `signatureHelp.activeParameter: points` | Declared name of the active parameter, wherever the server lists it. Use a zero-based index only for unnamed parameters |
| `signatureHelp.includes: points` | Whole word or phrase in the active signature's label |
| `documentSymbol.includes: Invoice, total` | Names in a flat or hierarchical document outline |
| `workspaceSymbol: Invoice` | Query `Invoice` returns an exact name match |
| `workspaceSymbol.location: ShippingManifest -> manifest` | The named symbol's location covers the labeled declaration |
| `linkedEditingRange: opening, closing` | The returned spans match these local labels in any order |
| `moniker.same: east` | The cursor and labeled declaration share a symbol identity |
| `moniker.different: west` | Their identifiers differ within a common scheme |
| `inlineCompletion: puts fee_total` | Explicitly request a suggestion at the line end and check the completed line |
| `inlineCompletion.automatic: puts unit_price` | Use the automatic trigger and check the completed line |
| `inlineValue: fee_total -> 42` | Mark the start of the local variable and specify its integer value |
| `prepareCallHierarchy: total` | A call hierarchy item with this name |
| `prepareTypeHierarchy: Invoice` | A type hierarchy item with this name |
| `incomingCalls: caller` | A prepared item has a caller with this name |
| `outgoingCalls: callee` | A prepared item calls this name |
| `supertypes: Base` | Immediate supertype of a prepared type |
| `subtypes: Derived` | Immediate subtype of a prepared type |
| `inlayHint.type: Array(Int32)` | Hint at this exact position shows this type, in any equivalent spelling |
| `inlayHint.parameter: hours` | Hint at this exact position shows this parameter name |
| `documentLink: red` | A link covering the cursor targets the file containing label `red` |
| `codeLens: actionable` | A single-line lens on this line supplies a nonblank title and command ID. No lens sits on a blank line, comment or closing delimiter |
| `documentColor: #18a0fb80` | RGBA channels and range match the marked hex color |
| `colorPresentation: #00ff00` | A proposed change produces this color and preserves surrounding source |
| `semanticTokens: class` | Full relative token stream identifies the cursor as `class` using the server's legend |
| `semanticTokensRange: class` | Same token check on a range response |
| `semanticTokensDelta: class` | Same check after applying a delta or accepting a full replacement |
| `diagnostic: error` | A pushed or pulled diagnostic with this severity starts on the cursor line |
| `diagnostic.empty: true` | The server reports that this file has no diagnostics |
| `diagnostic.noErrors: true` | The server reports no errors for this file; warnings, information and hints are allowed |
| `diagnostic.related: amount -> error` | Pull the file containing label `amount` and check its related report for an error on this line |
| `workspaceDiagnostic: error` | A workspace pull reports an error on the marked line in this file |
| `workspaceDiagnostic.empty: true` | A workspace report explicitly establishes that this file is clean |
| `workspaceDiagnostic.noErrors: true` | A workspace report has no errors; warnings, information and hints are allowed |
| `publishDiagnostics: error` | A published error starts on this line |
| `publishDiagnostics.empty: true` | An explicit publication clears the document's diagnostics |
| `formatting: total = 1 + 2` | Whole-document formatting produces the specified replacement line |
| `onTypeFormatting: ) -> puts(1 + 2)` | Check the line immediately after typing `)` |
| `onTypeFormatting: \n -> puts(1 + 2)` | Check the preceding line after typing a newline |
| `willSaveWaitUntil: total = 1 + 2` | Check the proposed edits before a manual save |
| `willSaveWaitUntil.unchanged: puts 1` | Check that clean source stays unchanged |
| `rangeFormatting: total = 1 + 2` | Format the marked line |
| `rangesFormatting: total = 1 + 2` | Format via the multiple-ranges provider |
| `codeAction.fix: puts greeting` | An enabled quick fix produces the specified replacement line |

The [search examples](fixtures/protocol/search_items.cr) accept completion
arrays or lists, plain or Markdown documentation, and identifier or declaration
ranges. Only matching items missing the requested detail are resolved.
The client forwards opaque `data`, including inherited list defaults. If a
matching item still lacks the optional detail, the result is `unobserved`.

For [linked editing](fixtures/protocol/linked.cr), label distinct occurrences
of the same text, including the cursor. For [monikers](fixtures/protocol/monikers.cr),
the runner compares opaque identifiers within each shared scheme. It ignores
import/export differences and excludes document-scoped identifiers across
files. Without a common scheme, both comparisons are `unobserved`.

For [inline completions](fixtures/protocol/inline.cr), omit leading indentation
from the expectation. The runner checks all suggestions in arrays or lists.
It accepts insertion or word replacement when the range is omitted and
checks explicit ranges and filter prefixes. Simple snippet placeholders
use their initial text. Suggestions requiring editor variables or transforms
are `unobserved` when no other suggestion matches. Commands never run.

Inline values use a synthetic stopped frame at the marked local. The server
can return the number, a named value such as `fee_total = 42`, a variable
lookup, or an expression identifying that local. The runner checks the
UTF-16 span and uses the source identifier for omitted names or expressions.
It never evaluates server expressions. Run `crystal run tools/verify_inline.cr`
to compile and execute the checked-in source and its expected completions,
checking the integer values in both versions.

For [document links](fixtures/projects/links/main.cr), mark a character inside
the path. The check compares local file destinations after URI decoding,
ignoring fragments. [Code lenses](fixtures/projects/lenses/spec/price_spec.cr)
can use any language, icon or command ID. Live runs never execute commands.
Only the [mock command specs](spec/execute_command_spec.cr) send `workspace/executeCommand`.
If a server advertises resolution, the runner passes incomplete links and
lenses back unchanged, including opaque `data`. It checks that the response
retains the range. A marked hint with `data` and no tooltip can also be
resolved; its position and visible text must survive the round trip.

For [colors](fixtures/protocol/colors.cr), mark the `#` in a hex string.
Write the expectation as `#RRGGBB` or `#RRGGBBAA`. The document color
range can include both quotes. Each channel must be in 0–1 and within
half an 8-bit step of the expected value. Presentation requests specify a
new color at the range reported by the server. Without a matching range the
presentation is unobserved. The runner applies `textEdit` or the label
plus any additional edits in memory, accepting equivalent short or long
hex and numeric or percentage `rgb()`/`rgba()` spellings.

For `codeAction.fix`, use `# @0` on the diagnostic line. The runner sends
available diagnostics from the server and requests quick fixes. It resolves
lazy actions when advertised and accepts any matching edit, regardless of
title. Command-only suggestions are unobserved because commands are never
executed. An empty response without diagnostic context is also unobserved.
Quick fixes run once outside the timing rounds.

Use `# @0` for whole-line formatting and save checks. The runner applies simultaneous edits in memory
and checks the entire document against the expected line replacement.
CRLF, final blank lines, and removal of the benchmark's leading blank line
are allowed. The examples follow `crystal tool format` with two spaces.

For [on-type formatting](fixtures/protocol/format_events.cr), put the caret
at the end of the source line. The request uses the cursor after the trigger,
including column zero of the next line for `\n`. Only triggers in the server's
`firstTriggerCharacter` or `moreTriggerCharacter` are tested. The editor
buffer already contains the typed character when the request is sent.

`willSaveWaitUntil` runs once per marker outside the timing rounds, preceded
by `willSave` if advertised. The runner inspects the proposed edits in memory
and stops before saving. A null or empty proposal passes the
[clean example](fixtures/protocol/save_clean.cr) and is `unobserved` when
the fixture asks for formatting. Servers can offer other save actions;
formatting on save is a behavior tested here, not an LSP requirement.
Run `crystal run tools/verify_format_events.cr` to compare the expectations
with Crystal's formatter and compile both source versions.

`diagnostic` checks what an editor would show, so an answer can arrive as
a pull, a notification or both. When the server supports pulls, the runner
merges its report with any notification for the current text. Otherwise it
waits up to five seconds for a notification that satisfies the check,
ignoring other URIs and stale versions. A clean file must stay clean for
half a second, since servers may publish an empty list before their analysis.
A silent server that has published for another document is **missing** an
expected error. If it never publishes, or the file should be clean, silence
is **unobserved** and excluded from the method denominator.

`publishDiagnostics` and `workspaceDiagnostic` test one transport and appear
only in their own projects. Servers may omit the version of a notification.
The [push project](fixtures/projects/push/main.cr) checks a type error, its removal and undo. Notifications do not enter
request timing rounds. Unversioned publications cannot prove which edit
triggered the report.

[Document pulls](fixtures/projects/document_diagnostics) require a
`diagnosticProvider`. The runner sends its identifier when supplied and
tracks `previousResultId` separately for each URI in the session. It accepts
full replacements or `unchanged` reports backed by a cached list. A full
report without a result ID retires that file's previous ID. Diagnostics
can arrive in the response or in progress messages with the request's
partial-result token. Failed pulls do not update the cache.

For `diagnostic.related`, mark the expected error in the affected file
and name a label in the file to request. The related check and cross-file
edit require `interFileDependencies`. If the server omits the optional
related report, the check is `unobserved`; the direct pull is assessed
separately. The example repairs an imported method's return value, then
undoes the repair and checks that the original error returns.

[Workspace diagnostics](fixtures/projects/workspace_diagnostics) require
`diagnosticProvider.workspaceDiagnostics`. After opening the project, the
runner combines partial reports for the request token with the final reply.
It sends the provider identifier when present and returns each file's opaque
result ID on subsequent pulls. A full report can replace the previous result
without issuing an ID. An unchanged report needs a cached result for that URI.
Missing files and stale document versions provide no evidence of recovery.
The cross-file edit requires `interFileDependencies` and change synchronization.
It changes `invoice_amount` from a string to an integer, checks that the
importing file clears its type error, then undoes the change.

`completion`, `documentSymbol`, `documentHighlight`, `definition`,
`declaration`, `typeDefinition`, `implementation` and `references` compare unordered sets by
default. Add `.includes` or `.excludes` for partial checks. Empty results
require an explicit `.empty: true`, also supported for `hover`. Location
checks use URI and exact start position (`targetSelectionRange` for links).
A plain navigation location may span a declaration when it fully covers
one unambiguous label on its first line. References still use exact starts.
Hover sections are a convention for testing common server output; LSP
doesn't specify a Crystal type field. Hover type checks parse both types
with Crystal's own parser and accept any equivalent spelling: unions in any
order, `String?`, tuple and named tuple braces, proc arrows, `Int32[2]`,
`UInt8*`, `Bytes` and a leading `::`. They do not resolve other aliases or
evaluate Crystal. A type with unknown parts that agrees otherwise, such as
`Array(_)`, `Hash(String, ?)` or a bare `Tuple`, is **partial**. A hover that
only shows a name or repeats an assignment states no type and is **missing**.
A type that contradicts the compiler is **wrong**. Name checks accept trailing parameter lists
on method labels while preserving owner qualification and `?` or `!`.

For [file-local visibility](fixtures/projects/file_privacy/main.cr), place
the cursor after a shared prefix. `completion.visible` accepts arrays and
completion lists, ignoring unrelated items and order. It checks labels and
explicit insertion text, accepting `::` qualification, parameter lists and
type annotations. A hidden suggestion is `wrong` even on an incomplete
list. Without a leak, an incomplete list is `unobserved`; a complete list
without the visible name is `missing`.

Document-local range checks require labels in the same file. Put an
inlay hint marker on the insertion point, e.g. just after a local name.
Use `diagnostic` with `error`, `warning`, `information` or `hint`. A
server that only pushes diagnostics is unsupported for pull checks.
See [protocol examples](fixtures/protocol) for complete fixtures.

For example, `def seats : Int32`, `def seats() : Int32` and
`::#seats() : Int32` all match `hover.signature: def seats : Int32`.
An unqualified expectation accepts a receiver such as `Venue#seats`.
Specify the receiver to require it. Arguments and declared returns still
have to match. Use `hover.equals` to check the full text including Markdown.

For `hover.type`, a method without a declared return can supply an inferred
type on the next nonblank line, for example `` → `Int32` ``. This line is
excluded from documentation checks. Types in arguments and examples in
the documentation do not count as return types.

Rename checks apply UTF-16 edits in memory and compare the resulting files
with the labeled replacements. They accept `changes` and `documentChanges`,
including edits split or combined differently, without modifying files on disk.
Override the expected text at a particular label with `label=text`. For
example, `rename: guest -> parameter=name guest, usage` expects the external
argument name `name` to stay available to callers. See
[arguments.cr](fixtures/navigation/arguments.cr).

Separate complete alternatives with `|` when more than one edit set is
valid. For example, [named_argument.cr](fixtures/navigation/named_argument.cr)
uses `rename: guest -> parameter=name guest, usage | parameter, usage, caller`.
The first option preserves the external name `name` and renames the local
parameter to `guest`. The second changes both names and updates the named
caller to `guest:`. The response must match one whole option exactly.
These checks cover the fixture's callers only; changing an external name
can still break callers outside the workspace.

### Multiple files

Put related `.cr` files in `fixtures/projects/<name>/`. Their relative paths
are preserved and they share one set of labels. Helper files may contain
only declarations. For example, [catalog/main.cr](fixtures/projects/catalog/main.cr)
checks references and rename across a `require` of
[product.cr](fixtures/projects/catalog/product.cr). Standalone files share a
server but have file-local labels.

Non-Crystal files inside each project are copied verbatim before the server
starts, including `shard.yml`, templates and nested configuration files.
Only `.cr` files are opened over LSP. Symlinks and `.git` contents are skipped.
No manifest is generated and the runner doesn't install dependencies.

Compare [catalog](fixtures/projects/catalog) without a manifest to
[single_target](fixtures/projects/single_target) with an executable target.
[multiple_targets](fixtures/projects/multiple_targets) has two entrypoints
sharing a module, and [library_only](fixtures/projects/library_only) has
a manifest without targets.

The runner validates all fixtures before launching any server. It rejects
unknown assertions, malformed markers, duplicate or unresolved labels and
out-of-bounds positions. It does not require the source to compile.

### Semantic edits

Mark the start of a line suffix to replace. Pair the original expectation
with an `after.` assertion at the same cursor:

```crystal
quantity = 42
#          ^ edit: "hello"
puts quantity
#    ^ hover.type: Int32
#    ^ after.hover.type: String
```

The replacement is literal Crystal source, including the quotes. Surrounding
whitespace is stripped. An empty `edit:` deletes the suffix; a caret just
past the last character appends text. Both operations preserve line numbers.
Keep labels outside the replaced text. Only `semanticTokensDelta` can
query inside it: the same UTF-16 offset must point to a character in both
versions. See the [literal](fixtures/protocol/token_literal.cr) and
[comment](fixtures/protocol/token_comment.cr) examples.

For token changes, the runner obtains a full stream and its opaque result ID
before `didChange`. It applies returned edits to the prior integer array,
or accepts a replacement stream. The server's legend determines the token
kind at the cursor. The runner carries the updated stream and ID into undo.
If the response has no ID it requests a fresh snapshot before undo. Without
a usable pre-change ID, the measurement is `unobserved` and skipped.

Each standalone fixture or isolated project can specify one edit and one
before/after pair. Use the same feature and cursor, with expectations that
distinguish the two states. A rename must request the same new name in both.
The edit and query may live in different files within a project, as in
[settings.cr](fixtures/projects/dependency/settings.cr) and
[main.cr](fixtures/projects/dependency/main.cr).

## Reading the tables

The summary, timing and freshness tables default to one row per server.
The method table keeps one column per server. `-v` or `--verbose` separates
the standalone fixtures and each isolated project, prints individual
assertions and shows each semantic edit and undo. Both modes run the same
checks in the same workspaces.

Overall rows sum counts and compute rates from those totals. Query percentiles
use all individual samples pooled across workspaces. Init, first query and
end RSS use the nearest-rank median of available session measurements. Peak
RSS is the highest sampled value across sessions.

- **Pass at first** counts the answers that were right immediately after the
  file opened. Every other column describes the settled answer: the runner
  repeats failed checks for up to two seconds, because the server may still
  be analyzing, and then confirms the checks that passed. The JSON export
  has both answers for each marker.
- **Missing** means null or empty, or a hover without a type. **Wrong** means
  a nonempty response failed the check. **Partial** means the type in a hover
  or hint is right as far as it goes. **Unsupported** means the capability
  wasn't advertised at initialization. Dynamic registration runs separately
  under `--lifecycle`. **Unanswered** means the server never replied or
  refused with an error. **Unobserved** means the runner lacked evidence to
  evaluate a check.
  The partial, unanswered and unobserved columns appear only when needed.

The summary comes from one full pass over the fixtures. **Init** measures
launch through the `initialize` response. **First query** starts at the first
`didOpen` and ends at the first supported query's response. This captures
indexing that blocks that answer. Background indexing can continue afterward.

The **Solved / accuracy** table compares feature groups. Prefer its **average** to a total
of all markers, where hovers alone outnumber everything else.

- **Solved** is the share of all markers with a right answer, whether the
  others were wrong, missing or unsupported. Unobserved ones are left out.
- **Accuracy** is the share of right answers among those given, so it shows
  how far you can trust an answer.
- **Average** is the mean solved share of the groups above it. **Editor
  extras** stay out of it: documentation layout, inlay hints, code lenses,
  linked editing, monikers, inline completion and values, and formatting on
  save or while typing. Good servers can differ on those.

Some markers can be solved without understanding Crystal. For comparison,
build a [server that only matches words](tools/words.cr) and score it too:

```sh
crystal build tools/word_server.cr -o words
crystal run src/main.cr -- --check microlite words
```

Timed runs take turns: every server runs one project before any server starts
the next, and a different server goes first each time. Compare latencies only
within one run. The [word matcher](tools/words.cr) does almost no work, so its
times show how much of each figure belongs to the transport and this runner.

The timing table excludes that first pass, push notifications, workspace
diagnostics, save requests and quick fixes. Documents stay open for two phases:

- **Warm:** repeat the suite 16 times without changing the documents.
- **Edit:** repeat it 16 more times, timing each `didChange` through the
  following query response. Alternate inserting and removing a leading blank
  line. Shift cursors and expected definition lines accordingly. Use full or
  incremental changes as advertised. Servers without change support get no
  edit samples. The shift can expose stale locations; it doesn't change types.

Each phase shows right answers over attempted queries and nearest-rank
p50, p95 and p99 across the right answers. A wrong or empty answer has no
time, since it can be fast by skipping the work. Seven supported checks
yield 112 attempts per phase. Servers that solve different checks also
answer different questions, so compare the pass counts first.

### Freshness after semantic edits

After the warm and line-shift benchmarks, the runner rechecks the original
answer. For push diagnostics it uses the observed baseline and waits for
new notifications after each edit. If the server lacks the feature or change support, or the response
doesn't uniquely match the original expectation, it skips that scenario.

The runner sends one unsaved change, queries immediately, then retries
25 ms after each unsuccessful reply for up to one second. It always sends
the inverse edit. It measures that undo only if the forward edit produced
a verified new answer. **First p50 ms** and **Correct p50 ms** summarize
observed first and correct responses respectively. Verbose mode shows a row
for each measured direction.

- **First ms:** time from sending `didChange` to the first response.
- **Correct ms:** time from the same change to the first response that
  satisfies only the target expectation, including retry delays. A dash
  means none was observed within the budget.
- **Stale:** the first response matched only the previous expectation.
  An answer matching both is `ambiguous`. Missing, wrong and RPC error
  responses are tracked separately from stale answers.
- **Stale rate:** stale first answers divided by measured changes with a
  first response. Skips, timeouts without a response and retries are excluded.
- **Correct within budget:** successful directions over all attempted
  directions, including timeouts. A skipped baseline contributes to neither.

These timings measure when a client observed an answer. Polling can miss
the exact instant the server finished updating.

Peak RSS is the largest `ps` sample taken roughly every 100 ms and at the end.
End RSS is sampled after sending `didClose`, before shutdown. Both add up the
server and its live descendants in one sample, because some servers analyze
code in compiler processes. A page shared between processes counts more than
once. `--server-rss` measures only the server process. Don't compare figures
from the two modes. Short spikes and detached workers can be missed. A zero
sample indicates unavailable data.

These small fixtures are smoke tests. Timings depend on caching, machine load
and the features each server supports.

## Acknowledgements

Thanks to [Olle Marmenlind](https://github.com/marmenlind) for
[marmennill-lsp-bench](https://github.com/marmenlind/marmennill-lsp-bench).
His [benchmark runner](https://github.com/marmenlind/marmennill-lsp-bench/blob/b8bf7b40961a9c6e40eec440c594de98b490a8e1/benchmarks/run_benchmarks.py#L105-L155)
inspired the pipelined opening queries and the comparison with later
answers in [`--behavior`](#startup-and-consistency). His
[LSP Audit checks](https://github.com/marmenlind/marmennill-lsp-bench/blob/b8bf7b40961a9c6e40eec440c594de98b490a8e1/lsp_audit/metamorphic.py)
informed the definition-to-references round trip, cursor stability and
line-shift checks in that mode.

Replaying his [v1 probes](https://github.com/marmenlind/marmennill-lsp-bench/tree/b8bf7b40961a9c6e40eec440c594de98b490a8e1/benchmarks/probes)
on LavinMQ, Kemal and crystal-db motivated new fixtures for rescue bindings,
typed Proc calls, nilable receivers and lazy fields. The crystal-db run
also inspired the [library discovery example](fixtures/projects/library_named_differently)
where the checkout directory and shard have different names.
