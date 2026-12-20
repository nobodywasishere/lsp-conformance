# Protocol data

`model.json` is a condensed adaptation of the
[Language Server Protocol 3.18 meta model](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/metaModel/metaModel.json)
by Microsoft and the LSP contributors, licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
`tools/import_model.cr` removes prose, deprecation and version annotations,
and writes one declaration per line. To update from a downloaded copy:

```sh
crystal run tools/import_model.cr -- path/to/metaModel.json
```

## Examples

`examples.json` has one entry per method. A request has `[params, result]`,
a notification has `[params]`. Use `null` for absent parameters. A string
beginning with `$` references a shared value; `$uri` and `$text` refer to
`sample.cr` in the temporary workspace. `--validate` checks both sides
against the local model, including inherited and optional fields. Example
results illustrate wire formats. Servers do not have to reproduce them.

## Live checks

`--wire -v` sends the `queries` group for advertised providers. The
`followups` group uses real results, including opaque data, item locations
and previous result IDs. On-type formatting needs a newline trigger.
The runner opens and closes the sample when requested and exercises the
advertised save hooks. The rest of `session`, `workspace` and `notifications`
illustrate messages that may require special client state or server support.
The run never executes returned commands or writes proposed edits.

Before the regular queries, the client immediately cancels one advertised
hover, document symbol or definition request. A `RequestCancelled` error
(`cancelled`) and a well-formed normal response (`completed`) are both
allowed. A timeout indicates the original request received no reply within
ten seconds. The regular queries then exercise the same connection.

After the query group, the client sends an unfamiliar `$/` notification
and a `$/conformanceUnknown` request. The notification may be ignored.
The request must receive JSON-RPC `MethodNotFound` (-32601), reported as
`method-not-found`. A success response or another error code is `invalid`.
The client then repeats an advertised hover, document symbol or definition
request on that connection. A structurally valid result, including an
allowed null, counts as `recovered`. This checks responsiveness separately
from the error code and the semantic scores.

* `valid` means the response has an allowed shape. Additional fields are
  welcome. `empty` counts allowed nulls, empty arrays and empty `items` lists.
* `optional-null` means the reply matches if explicit nulls on optional
  properties are treated as omissions. Follow-ups still run.
* `unsupported` means the provider or relevant trigger was unavailable.
  `no-input` means a previous reply supplied no usable item or result ID.
* `received` counts recognized incoming messages with valid parameters.
  `invalid` counts malformed result or parameter shapes. `rpc-error`
  records errors separately; some requests legitimately return errors.

The validator checks payload types, not transport framing, URI syntax,
all cross-field invariants, or whether suggestions are useful. The
semantic fixtures and mock-server specs cover those behaviors separately
where indicated. Wire counts are independent of the benchmark score.

## Mock commands

Run `crystal spec spec/execute_command_spec.cr` to exercise
`workspace/executeCommand` over stdio with the built-in mock. Only
`crystalFixture.echo` and `crystalFixture.noop` are allowed, and each must
appear in `executeCommandProvider.commands`. The mock returns JSON without
launching programs. Live runs never send this request.

Each [example](execute_command.json) lists the exact `params` and acceptable
`results`. Echo accepts the argument array directly or under `echo`. Object
key order is immaterial; array order and duplicates matter. Noop returns
`null` with omitted or empty arguments. These conventions are specific to
the mock. LSP leaves command semantics to the implementation. Tests also
cover absent and malformed providers, unrelated command names, reordered
values, and JSON-RPC errors `-32601`, `-32602` and `-32603`.

## Lifecycle scenarios

Run `crystal run src/main.cr -- --lifecycle` with optional server names.
Each server gets a new temporary workspace. Seven small [Crystal sources](lifecycle)
provide expected symbols: start each with `class Name` and give it a unique
name. `--validate` checks this convention. `--lifecycle` prints its own
results because these scenarios change files and depend on optional events.

* **Workspace edits.** Only `--lifecycle` advertises `workspace.applyEdit`.
  The headless client starts the two document display snapshots at version
  1. `changes` and `documentChanges` are accepted; the latter takes
  precedence when both are present. Within each document edit, all ranges
  refer to the original text. Successive ordered edits use the staged
  versions. A numeric version must match exactly. A null version or URI
  map uses the current snapshot. A text change increments its version.
  The client normalizes line endings to LF. No server edit reaches disk.

  The client advertises transactional handling. If any part fails, all
  text and versions stay unchanged. `applied: false` includes a reason
  and, for ordered changes, the zero-based `failedChange` index. Unsafe
  targets, resource operations, snippets and edits requiring confirmation
  are `refused`. A version mismatch is `stale`. Invalid ranges, unresolved
  annotations and malformed requests are `wrong`. Malformed parameters
  receive JSON-RPC error `-32602`. An empty edit can succeed without
  earning a pass. Silence is `unobserved`. A pass records an actual
  in-memory change; the [mock exchanges](apply_edit.json) also verify
  the exact resulting text. Run `crystal spec spec/apply_edit_spec.cr`.
* **Document display.** Only `--lifecycle` advertises
  `window.showDocument.support`. The client simulates `window/showDocument`
  for two in-memory snapshots: [inventory.cr](lifecycle/primary.cr) and
  [Shelf 💎.cr](lifecycle/display.cr). It accepts equivalent percent escapes,
  local `file:` URIs with an empty authority or `localhost`, and `./`
  segments. It never reads a server-selected path or launches an app.

  `takeFocus: true` changes simulated focus. Otherwise focus stays put.
  An optional selection can be a cursor or a range. UTF-16 columns past
  the end of a line clamp to its length. External requests, other resources,
  parent traversal, missing lines and split surrogate pairs receive
  `success: false`. A valid display returns `success: true`. Malformed
  parameters, including reversed ranges, receive `-32602`.
  The summary reports `unobserved` for silence, `refused` for refusals
  alone, `pass` for at least one accepted request and `wrong` for any
  malformed request. Run `crystal spec -e ShowDocument` for the
  [mock exchanges](show_document.json); `$root` is the workspace URI and
  `$path` its encoded path.
* **Window messages and telemetry.** The client observes `window/logMessage`,
  `window/showMessage`, `window/showMessageRequest` and `telemetry/event`
  from initialization through the lifecycle checks. Each method is reported
  separately. Silence is `unobserved`. Any invalid message leaves that
  method `wrong` even if a later one is valid. The runner records outcomes
  without printing or forwarding message text or telemetry.

  Window messages accept all five LSP 3.18 types and arbitrary string
  content. A prompt may omit `actions`, supply an empty list, or provide
  titled actions with additional properties. Live runs always dismiss
  prompts with `null`. A mock test selects the second action and checks
  that its full object survives even if titles repeat. Invalid prompt
  parameters receive `-32602`. Notifications receive no reply. Telemetry
  accepts any JSON value including explicit `null`; missing `params` and
  request IDs on notifications are invalid. [Message scripts](messages.json)
  include both valid and invalid exchanges. Run `crystal spec -e WindowMessages`.
* **Trace levels.** The lifecycle client explicitly initializes `trace` to
  `off`, then sends `$/setTrace` for `messages`, `verbose`, `messages`
  and `off` in one session. LSP defines no capability flag for these
  notifications. The client sends the same read-only workspace symbol
  query at each new level when supported. Otherwise it repeats the setting
  after each reduction to provide traffic at the new level.

  Each `$/logTrace` must be a notification with a string `message`.
  At `verbose`, the additional `verbose` string is optional. At `messages`
  even an empty `verbose` field is inappropriate. At `off` any trace is
  inappropriate. Message wording, language and frequency are unrestricted.
  `window/logMessage` is independent. The runner retains only outcomes.

  A server can trace receipt of a level change under its previous setting.
  During the first 20 ms of a reduction the runner checks payload shape
  only, then observes the probe and another 25 ms of traffic. Notifications
  have no acknowledgement, so phase attribution is approximate. A dynamic
  `$/setTrace` pass requires compatible output in all three enabled phases
  and silence after disabling. Missing evidence is `unobserved`. A pass
  does not imply the server produces extra detail at `verbose`.
  [Trace scripts](trace.json) supply mock notifications by phase, including
  deliberate violations. Run `crystal spec -e TraceRun` to exercise them.
* **Server-initiated work-done progress.** Only `--lifecycle` advertises
  `window.workDoneProgress`. It answers `window/workDoneProgress/create`
  with `null` for a fresh string or signed 32-bit integer token. Invalid
  or reused tokens receive `-32602`. Each token must have one `begin`,
  zero or more `report` notifications and one `end` on `$/progress`.
  The client distinguishes `0` from `"0"` and accepts interleaved tasks.
  Titles and messages may use any language. Optional fields may be omitted;
  percentages, when present, must be integers in 0–100. Finishing at 100%
  and strictly increasing percentages are not required.

  The client sends `window/workDoneProgress/cancel` once per task whose
  `begin` offers cancellation. This is a test policy; LSP also permits
  cancellation for other reasons. In-flight reports and ordinary completion
  can race the notification. `ended` records a matching end, with no claim
  that the server interrupted the operation. The runner allows up to one
  extra second for unfinished work at the end of the session. Silence and
  incomplete observations are `unobserved`; malformed or misordered events
  are `wrong`. These results are separate from request cancellation and
  diagnostic partial results.

  The [mock scripts](progress.json) list tokens to create, then `[token,
  value]` pairs to send after the replies (`events`) or on cancellation
  (`onCancel`). Run `crystal spec -e WorkProgress` for positive cases and
  deliberately invalid sequences.
* **Cross-target hovers.** LSP defines no compiler-target setting. A server
  can opt in by returning a list of supported triples in its initialize
  result under `capabilities.experimental.crystalFixture.targets`. For
  example: `["x86_64-unknown-linux-gnu", "aarch64-unknown-linux-gnu"]`.
  Without hover, open/close synchronization and at least two distinct
  [known targets](targets/types.json), the comparison is `unsupported`.

  The client opens the [same source](targets/conditional.cr) at a separate
  URI per target. The server requests `crystalFixture.target` via
  `workspace/configuration` with that URI as `scopeUri`. The parent section
  and whole configuration also include the target. A missing scoped pull
  leaves that target `unobserved`. All buffers stay open while the client
  checks the OS and CPU probes, retrying delayed analysis for up to one
  second per hover. Each target and the combined result are reported
  separately from baseline scores. Run `crystal spec -e TargetRun` for
  mock exchanges and `crystal run tools/verify_language.cr -- --targets-only`
  for the compiler checks.
* **Scoped settings.** The lifecycle client answers `workspace/configuration`
  in item order, including duplicate items, whole configurations and
  missing sections (`null`). `answered` records a callback; malformed
  batches receive an invalid-params error and count as `rejected`.
  The scenario uses the optional `crystalFixture.compileFlags` setting.
  Its default is `[]`. A subscription to that section, its parent or all
  settings enables `workspace/didChangeConfiguration`. The runner sets
  `["fixture_labels"]` only for `stock labels.cr`, then sends `settings:
  null` so the server can request each scope again. No document is edited.

  A behavioral check requires open/close sync, hover, an initial scoped
  pull and an explicit fixture section in the subscription or scoped pull.
  The [stock](configuration/stock.cr) hover should change from `Int32` to
  `String`, as with `crystal run protocol/configuration/stock.cr -Dfixture_labels`.
  The [control](configuration/control.cr) should stay `Int32`. Each check
  requires a verified baseline. The runner retries for up to one second;
  retaining the original stock type is `stale`. A pass requires a new
  scoped pull. Unrelated subscriptions or revoked registrations do not
  trigger notifications. These setting names are a fixture convention;
  LSP does not define a Crystal configuration schema.
* **Virtual document content.** LSP leaves the meaning of provider URIs to
  the server. This optional scenario uses `crystal-fixture://workspace/Stock%20%F0%9F%92%8E.cr`
  as a mirror of `Stock 💎.cr` in the temporary workspace root. A static or
  dynamic `workspace/textDocumentContent` provider must list the
  `crystal-fixture` scheme to opt in. Other schemes are `unsupported` here.
  The runner writes the [original](content/before.cr), checks the returned
  `text`, then writes the [replacement](content/after.cr). It sends file
  events only to matching watchers. A `workspace/textDocumentContent/refresh`
  request for the same URI triggers another read of the original virtual
  URI. Scheme and host case, equivalent percent escapes, and LF versus CRLF
  are accepted. Path case and other whitespace remain significant.
  Returning the original text is `stale`. Without a verified baseline or
  matching callback within one second the refresh is `unobserved`.
* **Server-initiated refresh.** Only `--lifecycle` advertises refresh support.
  The [original spec](refresh/before.cr) and its [replacement](refresh/after.cr)
  exercise diagnostics, semantic tokens, inlay hints and code lenses. The
  edit introduces an intentional type error, changes a number to a string
  and moves the test declaration. A separate [valid program](refresh/values_before.cr)
  and its [edited version](refresh/values_after.cr) exercise folding ranges
  and inline values. The `if` block grows by two lines so that the original
  and updated folds are distinct whether the server includes the closing
  `end` or leaves it visible. The simulated debugger stop moves from `count`
  to `total` after an emoji. The runner accepts rendered integer values,
  variable lookups and expressions identifying the local.

  For each pair, the runner checks the supported providers, then sends one
  unsaved change using the server's synchronization mode. The client
  acknowledges requests with `null`, coalesces duplicates, and re-queries
  the corresponding providers. It accepts full or range token providers,
  multipart hints and resolved lenses. It checks the first refreshed answer
  for the expected change and for retained old results. `stale` means the
  old assertion still matched, even alongside the new answer. No post-edit request within one second or
  no verified baseline means `unobserved`. Servers can update without
  sending callbacks. Notifications without IDs do not count as requests.
  The runner checks the edited document only; it does not measure how
  refreshes propagate across all open editors.
* **Registration.** The client advertises workspace folders, dynamic file
  operations, watched files and notebook sync. It processes callbacks between notifications
  and during requests. A batch with a duplicate ID, unknown removal or
  invalid options is rejected atomically. The client waits 250 ms after
  initialization for registrations and continues processing callbacks
  during the run. `accepted` records an acknowledged callback, not a
  semantic pass. A server may use static providers or never revoke one.
* **Workspace folders.** The initial root and a separate folder with a space
  in its path each contain `inventory.cr` with a distinct class. The client
  sends `workspace/didChangeWorkspaceFolders` for a server that requests
  notifications at initialization or registers later. It honors revocation
  by registration ID. `workspace/workspaceFolders` queries receive the current
  list; `answered` records that a callback occurred.
  The `add` check looks for a previously absent class at its new URI, and
  `both roots` checks that the original class remains searchable. The runner
  removes the second folder from the workspace while leaving its files on
  disk. `remove` requires prior discovery and reports `stale` if the removed
  class remains indexed. `retained root` checks that the original symbol
  survives. No symbol provider means these observations are `unobserved`.
* **Files.** Create `src/parcel.cr`, rename it to `src/renamed parcel.cr`,
  then delete it. Match registrations by scheme, glob, case options and
  file kind. Send matching `will` requests before disk changes and `did`
  notifications afterwards. Null and empty edits are equivalent for this
  standalone class. Nonempty proposed edits are `unapplied`; the runner
  never writes to a server-selected path. Registered file watchers receive
  a delete/create pair for a rename, filtered by path and watch mask.
  If both channels fire, `sent` avoids crediting the same observation twice.
* **Notebooks.** A matching `jupyter-notebook` selector opens a Crystal
  code cell. Replace its class, insert and remove a second cell, save if
  requested, then close. The runner checks the cell outline after each
  content change and after save, accepting nested or flat symbols with a
  workspace-symbol fallback. The save check verifies retained content;
  it cannot establish whether a server performed additional save processing.
* **Evidence.** File checks warm up workspace search before creation.
  Allow up to one second per observation for indexing. Check the exact
  symbol name and URI, ignore unrelated fuzzy matches, and require stale
  paths to disappear. Removal and close require evidence that the server
  previously indexed the symbol. `unobserved` means that evidence or the
  observation provider was absent. `unsupported` indicates no matching
  capability or selector. An editor may legitimately omit notebook cells
  from its workspace index or retain closed files; these tests describe
  editor behavior and do not establish an LSP violation.
