# Crystal LSP conformance

Run the same annotated Crystal files against language servers over stdio.
The suite scores 31 LSP methods across Crystal language examples,
editor operations and unsaved changes. See [coverage](COVERAGE.md) for
the specification references, fixture map and limits of the scores.
It uses only the Crystal standard library (tested with Crystal 1.22.3 on macOS).

From the repository root:

```sh
crystal run src/main.cr                       # all installed servers
crystal run src/main.cr -- microlite lattice  # selected servers
crystal run src/main.cr -- --check            # skip the 32 timing rounds
crystal run src/main.cr -- --wire -v          # independent protocol shape checks
crystal run src/main.cr -- -v microlite       # workspace and assertion details
crystal run src/main.cr -- --server-logs liger # show prefixed server logs
crystal run src/main.cr -- --validate         # fixtures only, no server
crystal run src/main.cr -- -v --validate      # counts by LSP method
crystal run tools/verify_language.cr          # compiler-check language examples
crystal spec                                 # test the harness
```

`servers.json` maps names to executable and argument arrays. Add binaries
to `PATH` or use absolute paths in the config. For sibling checkouts:

```sh
PATH="$PWD/../liger/bin:$PWD/../crystalline/bin:$PATH" crystal run src/main.cr
```

Only run trusted servers and fixtures: language servers may execute code.
Each server gets a fresh temporary workspace for the standalone fixtures
and a separate session for each project under `fixtures/projects/`.
Server stderr is discarded by default. `--server-logs` forwards it to stderr
with a prefix such as `[liger]`, independently of `--verbose`. Harness errors
remain visible in both modes. Missing executables are skipped by default.
An explicitly requested missing server, a failed session, or no completed
runs gives a nonzero exit code. Failed expectations are reported without
failing the command. A baseline or timing-round request timeout (10 seconds)
ends the current workspace session. `--check` still runs semantic edits
and undos but omits the warm and line-shift phases and their table.

The method table pools workspaces per server, including in verbose mode.
Each cell shows passes divided by tested assertions (pass, wrong or missing).
Unsupported checks appear separately. Compare rows to see performance on
less frequent operations without letting the many hover examples dominate.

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
| `completion.includes: size, empty?` | Both completion labels appear |
| `completion.excludes: secret` | No item has that label |
| `definition.empty: true` | Null or empty result |
| `rename: total -> declaration, usage` | Replace exactly the two labeled identifiers with `total` |
| `declaration: method` | Declaration locations |
| `typeDefinition: klass` | Type definition locations for the expression |
| `implementation.includes: derived` | Implementations include the labeled declaration |
| `documentHighlight: binding, use` | Exact identifier spans in this file |
| `prepareRename: use` | Exact identifier range, placeholder range or matching client default word |
| `selectionRange: use` | Nested selection chain contains this identifier span |
| `foldingRange: finish` | Fold starts on the cursor line and ends at the label; a closing `end` can remain visible |
| `signatureHelp.activeParameter: 1` | Second parameter of the active signature (zero-based) |
| `signatureHelp.includes: points` | Substring in the active signature's label |
| `documentSymbol.includes: Invoice, total` | Names in a flat or hierarchical document outline |
| `workspaceSymbol: Invoice` | Query `Invoice` returns an exact name match |
| `prepareCallHierarchy: total` | A call hierarchy item with this name |
| `prepareTypeHierarchy: Invoice` | A type hierarchy item with this name |
| `incomingCalls: caller` | A prepared item has a caller with this name |
| `outgoingCalls: callee` | A prepared item calls this name |
| `supertypes: Base` | Immediate supertype of a prepared type |
| `subtypes: Derived` | Immediate subtype of a prepared type |
| `inlayHint.includes: Int32` | Hint at this exact position contains the text, including multipart labels |
| `semanticTokens: class` | Full relative token stream identifies the cursor as `class` using the server's legend |
| `semanticTokensRange: class` | Same token check on a range response |
| `semanticTokensDelta: class` | Same check after applying a delta or accepting a full replacement |
| `diagnostic: error` | A pulled diagnostic with this severity starts on the cursor line |
| `diagnostic.empty: true` | A full pull report has no diagnostics in this document |
| `publishDiagnostics: error` | A published error starts on this line |
| `publishDiagnostics.empty: true` | An explicit publication clears the document's diagnostics |
| `formatting: total = 1 + 2` | Whole-document formatting produces the specified replacement line |
| `rangeFormatting: total = 1 + 2` | Format the marked line |
| `rangesFormatting: total = 1 + 2` | Format via the multiple-ranges provider |
| `codeAction.fix: puts greeting` | An enabled quick fix produces the specified replacement line |

For `codeAction.fix`, use `# @0` on the diagnostic line. The runner sends
available diagnostics from the server and requests quick fixes. It resolves
lazy actions when advertised and accepts any matching edit, regardless of
title. Command-only suggestions are unobserved because commands are never
executed. An empty response without diagnostic context is also unobserved.
Quick fixes run once outside the timing rounds.

Use `# @0` for formatting. The runner applies simultaneous edits in memory
and checks the entire document against the expected line replacement.
CRLF, final blank lines, and removal of the benchmark's leading blank line
are allowed. The examples follow `crystal tool format` with two spaces.

Push checks require document open/close synchronization. The runner waits
up to two seconds for a matching baseline, ignoring other URIs and stale
versions. Servers may omit the version. Silence is **unobserved**, excluded
from the method denominator. The [push project](fixtures/projects/push/main.cr)
checks a type error, its removal and undo. Notifications do not enter
request timing rounds. Unversioned publications cannot prove which edit
triggered the report.

`completion`, `documentSymbol`, `documentHighlight`, `definition`,
`declaration`, `typeDefinition`, `implementation` and `references` compare unordered sets by
default. Add `.includes` or `.excludes` for partial checks. Empty results
require an explicit `.empty: true`, also supported for `hover`. Location
checks use URI and exact start position (`targetSelectionRange` for links).
A plain navigation location may span a declaration when it fully covers
one unambiguous label on its first line. References still use exact starts.
Hover sections are a convention for testing common server output; LSP
doesn't specify a Crystal type field. Hover type checks accept equivalent
simple union and nilable spellings, positional tuple braces and simple
proc arrows, `Int32[2]` and `UInt8*`. They do not resolve arbitrary aliases
or evaluate Crystal. A hover that only repeats an assignment does not
establish the inferred type. Name checks accept trailing parameter lists
on method labels while preserving owner qualification and `?` or `!`.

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
Keep the query and any labels outside the replaced text.

Each standalone fixture or isolated project can specify one edit and one
before/after pair. Use the same feature and cursor, with expectations that
distinguish the two states. A rename must request the same new name in both.
The edit and query may live in different files within a project, as in
[settings.cr](fixtures/projects/dependency/settings.cr) and
[main.cr](fixtures/projects/dependency/main.cr).

## Reading the tables

The summary, timing and freshness tables default to one row per server.
The method table keeps one column per server. `-v` or `--verbose` separates
the standalone workspace and each isolated project, prints individual
assertions and shows each semantic edit and undo. Both modes run the same
checks in the same workspaces.

Overall rows sum counts and compute rates from those totals. Query percentiles
use all individual samples pooled across workspaces. Init, first query and
end RSS use the nearest-rank median of available session measurements. Peak
RSS is the highest sampled value across sessions.

- **Missing** means null or empty. **Wrong** means a nonempty response
  failed the check or the server returned a request error. **Unsupported**
  means the capability wasn't advertised
  at initialization. Dynamic registration isn't handled. **Unobserved**
  means the runner lacked evidence to evaluate a push or quick-fix check.
  This column appears only when needed.

The first table scores one full pass over the fixtures. **Init** measures
launch through the `initialize` response. **First query** starts at the first
`didOpen` and ends at the first supported query's response. This captures
indexing that blocks that answer. Background indexing can continue afterward.

The timing table excludes that first pass, push notifications and quick
fixes. Documents stay open for two phases:

- **Warm:** repeat the suite 16 times without changing the documents.
- **Edit:** repeat it 16 more times, timing each `didChange` through the
  following query response. Alternate inserting and removing a leading blank
  line. Shift cursors and expected definition lines accordingly. Use full or
  incremental changes as advertised. Servers without change support get no
  edit samples. The shift can expose stale locations; it doesn't change types.

Each phase shows passing responses over attempted queries and nearest-rank
p50, p95 and p99 across all responses, including wrong and empty answers.
For example, seven supported checks yield 112 samples per phase.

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
End RSS is sampled after sending `didClose`, before shutdown. Both measure
only the server process. Short spikes can be missed.

These small fixtures are smoke tests. Timings depend on caching, machine load
and the features each server supports.
