# Coverage and interpretation

The starting points are Crystal's [Syntax and Semantics reference](https://crystal-lang.org/reference/1.22/syntax_and_semantics/)
and the [LSP 3.18 specification](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/specification/)
and [request model](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/metaModel/metaModel.json).
The unit of scoring is one marker. `-v --validate` prints the current
distribution. Hover has many more examples than the other methods. The
[score by feature group](README.md#reading-the-tables) gives each kind of
question the same weight.

## Coverage matrix

The [generated matrix](MATRIX.md) maps the Crystal 1.22 **Syntax and
Semantics** navigation to representative fixtures and every LSP 3.18
method to baseline and edit marker counts. It also lists evidence from
conditional requests and lifecycle scenarios. The Crystal mapping and
secondary LSP classifications are manually reviewed; marker counts and
method names come from the fixture loader and metamodel. A linked file
does not establish that every feature on a page is tested.

The [fixture inventory](MATRIX.md#language-examples-by-editor-feature) shows
the distinct baseline and after-edit assertions in every source file. The
matrix spec checks that every scored method also occurs in a language,
project, negative or recovery example.

[The parser inventory](spec/syntax_coverage_spec.cr) visits marker-free
baseline files with Crystal's parser. All 95 concrete AST node classes
in Crystal 1.22.3 occur, including direct instance variable reads, verbatim
macros and assembly operands. The test derives the set from the installed
compiler so a new node requires review. Node presence measures syntax
breadth only. Many different expressions share the same call node.

Cross-target editor checks
require [explicit support](protocol/README.md#lifecycle-scenarios).
`workspace/executeCommand` has [mock-only coverage](protocol/execute_command.json).
[`--compliance`](README.md#protocol-compliance) tests invalid ordering, repeated
initialization, error codes and shutdown. Live runs never execute server
commands.

Regenerate offline with `crystal run tools/update_matrix.cr`. To verify
the page inventory too, pass the downloaded reference index:

```sh
curl -fsSL https://crystal-lang.org/reference/1.22/syntax_and_semantics/index.html -o crystal-index.html
crystal run tools/update_matrix.cr -- crystal-index.html
```

In `tools/crystal_pages.txt`, each line lists a page slug, a fixture path
relative to `fixtures/language/` or `fixtures/` without `.cr`, and a note.
Use `-` for an overview and `?` for a missing fixture.

## Comparing servers

Use the same fixture revision, toolchain, target and run mode for each
server. The runner uses advertised capabilities and the same expectations
for every executable. Compare pass/tested by method alongside unsupported
and unobserved counts. A server that implements more features may attempt
many more checks. The grouped average counts unsupported checks as unsolved
and leaves out features where servers can reasonably differ.

The compiler establishes type expectations and whether invalid examples
compile after repair. A diagnostic check uses the line and severity,
independently of message wording
and of whether the server pushes it or answers a pull. Navigation, rename and reference checks
use source bindings. Protocol checks accept the supported equivalent
response forms documented in the [marker reference](README.md#assertions).
Suggestions, inlay hints, token categories, documentation presentation and
recovery from incomplete source are editor behavior samples. The LSP permits
different choices. A miss on those examples alone cannot establish a
protocol violation. Servers receive identical inputs for each scenario,
subject to capability negotiation and the responses needed for follow-ups.

## Crystal

The table maps language topics to representative examples. A fixture tests
the editor answers marked in its source. For example, the assembly example
checks navigation and the return type of a method containing inline assembly;
it cannot tell whether a compiler emits the right instructions.

| Reference topics | Examples under `fixtures/` |
|---|---|
| Program, comments, documentation, interpolation boundaries | [comments](fixtures/navigation/comments.cr), [docs](fixtures/navigation/docs.cr), [UTF-16](fixtures/navigation/unicode.cr) |
| Nil, Bool, integers, floats, Char, Symbol, regex and captures | [scalars](fixtures/language/literals/scalars.cr), [numbers](fixtures/language/literals/numbers.cr) |
| String, heredoc, percent literals, command literals | [strings](fixtures/language/literals/strings.cr); `typeof` avoids executing the command |
| Array, Hash, Set, Range, Tuple, NamedTuple, Slice, StaticArray | [collections](fixtures/language/literals/collections.cr), [ranges](fixtures/language/literals/ranges.cr), [tuple edit](fixtures/edits/tuple.cr) |
| Assignment, locals, multiple assignment, splats, compound operators | [assignments](fixtures/language/flow/assignments.cr), [destructuring](fixtures/navigation/destructuring.cr), [operators](fixtures/language/flow/operators.cr) |
| Truthiness, `if`, ternary forms, `unless`, negation, `&&`, `\|\|`, nil and type guards | [conditions](fixtures/language/flow/conditions.cr), [guards](fixtures/language/flow/guards.cr), [conditional edit](fixtures/edits/conditional.cr) |
| Postfix `if` and `unless` | [Guarded expressions, conditional assignment, return, next and break](fixtures/language/flow/postfix.cr) |
| `case`, exhaustive `in`, implicit receivers, `while`, `until`, `next`, `break`, `select`, channels | [case](fixtures/language/flow/case.cr), [loops](fixtures/language/flow/loops.cr), [channels](fixtures/language/flow/channels.cr) |
| Requires, relative paths, wildcards, reopening and deduplication | [relative](fixtures/projects/relative), [wildcard](fixtures/projects/wildcard), [require once](fixtures/projects/require_once) |
| File-local privacy and shadowing | [Caller](fixtures/projects/file_privacy/main.cr) and [required file](fixtures/projects/file_privacy/parcel.cr): public access, private helpers, same-named classes and methods, navigation and completion |
| Objects, constructors, `allocate`, `finalize`, fields, class methods and variables | [lifecycle](fixtures/language/methods/lifecycle.cr), [structs](fixtures/language/methods/structs.cr), [accessors](fixtures/language/macros/builtins.cr) |
| Inference, unions, restrictions, overloads, recursive returns, `NoReturn` | [unions](fixtures/language/types/unions.cr), [dispatch](fixtures/language/methods/dispatch.cr), [recursion](fixtures/language/methods/recursion.cr), [uncalled](fixtures/uncalled.cr) |
| Default, external and named arguments, splats, double splats, operator methods, visibility | [parameters](fixtures/language/methods/parameters.cr), [splats](fixtures/language/methods/splats.cr), [operators](fixtures/language/methods/operators.cr), [visibility](fixtures/language/methods/visibility.cr) |
| Inheritance, abstract and virtual dispatch, modules, `include`, `extend`, `super`, `previous_def` | [inheritance](fixtures/language/methods/inheritance.cr), [reopening](fixtures/language/methods/reopening.cr), [implementations](fixtures/protocol/implementations.cr), [module edit](fixtures/edits/include.cr) |
| Generics, free variables, `forall`, variadic and numeric type parameters | [generics](fixtures/language/types/generics.cr), [variadic](fixtures/language/types/variadic.cr), [generic getter](fixtures/generic.cr) |
| Constants, namespaces, enums, flags, aliases, type grammar | [constants](fixtures/language/types/constants.cr), [enums](fixtures/language/types/enums.cr), [aliases](fixtures/language/types/aliases.cr), [grammar](fixtures/language/types/grammar.cr) |
| Blocks, scoped yield, forwarding, capture, proc literals, closures | [blocks](fixtures/language/methods/blocks.cr), [scoped yield](fixtures/language/methods/scoped_yield.cr), [procs](fixtures/language/methods/procs.cr), [closure edit](fixtures/edits/closure.cr) |
| Exceptions, `raise`, `rescue`, `else`, `ensure` | [exceptions](fixtures/language/flow/exceptions.cr) |
| `is_a?`, `nil?`, `responds_to?`, `as`, `as?`, `typeof`, autocasting | [reflection](fixtures/language/types/reflection.cr), [autocast](fixtures/language/types/autocast.cr), [narrowed completions](fixtures/navigation/specialization.cr) |
| Macro methods, hooks, fresh variables, ID generation, loops, macro yield, reflection, annotations | [macro fixtures](fixtures/language/macros), [macro edit](fixtures/edits/macro.cr) |
| Layout, size, alignment, offset, `uninitialized`, `pointerof`, `asm`, unsafe operations | [primitives](fixtures/language/primitives) |
| Compile-time flags and target-dependent branches | [Default target](fixtures/language/macros/flags.cr), [cross-target conditionals](protocol/targets/conditional.cr) and [expected types](protocol/targets/types.json) |
| C libraries, functions, `out`, `to_unsafe`, structs, unions, enums, variables, constants, opaque types, aliases, callbacks | [bindings](fixtures/language/bindings) |

`crystal run tools/verify_language.cr` checks each `fixtures/language/`
file independently with `crystal build --no-codegen`. Place `hover.type`
under the identifier in `p variable` or `puts variable`, or under the
outermost method name in a simple assignment such as `result = cache.read`.
Mark `inlayHint.type` immediately after the variable in the assignment.
The verifier inserts a compile-time comparison of `typeof(variable)` and
each expected type. This lets the same fixture independently check the
call's hover, the binding's inlay and the later read's hover. Do not use
nested call expressions for call-site probes; their types need not match
the assignment's result.
Crystal only specializes reachable code, so call methods containing probes.
No executable is linked or run. Crystal macros can execute during compilation;
use trusted fixtures. The compiler check does not verify navigation labels.

Several examples combine language features that affect the same answer.
[Rescue bindings](fixtures/language/flow/rescue_bindings.cr) and
[sibling scopes](fixtures/language/flow/sibling_scopes.cr) test which
declaration owns a use. [Lazy fields](fixtures/language/flow/lazy_fields.cr)
and [loop guards](fixtures/language/flow/loop_guards.cr) test narrowing.
[Proc members](fixtures/language/methods/proc_members.cr),
[typed yields](fixtures/language/methods/yielded_types.cr),
[nested callbacks](fixtures/language/methods/nested_callbacks.cr) and
[chains](fixtures/language/methods/chained_calls.cr) carry types across calls.
[Generic fields](fixtures/language/types/generic_fields.cr),
[qualified returns](fixtures/language/types/qualified_returns.cr) and
[abstract dispatch](fixtures/language/types/abstract_dispatch.cr) probe
concrete receiver types at call sites.

Seven library projects exercise discovery without executable targets.
They cover a [directory and shard with different names](fixtures/projects/library_named_differently),
[nested requires](fixtures/projects/library_nested_requires),
[reopened classes](fixtures/projects/library_reopenings),
[transitive dependencies](fixtures/projects/library_indirect_dependency),
[spec callers](fixtures/projects/library_with_specs),
[multiple consumers](fixtures/projects/library_multiple_consumers) and
[two plausible entrypoints](fixtures/projects/library_ambiguous_entrypoints).
The last checks navigation from both files and workspace references across
them. The suite leaves entrypoint selection to the server.

For [specialized generics](fixtures/language/types/specializations.cr),
[macro overloads](fixtures/language/macros/named_overloads.cr) and other
language edits, the verifier compiles both versions and substitutes the
after-marker expectation for the changed check. The [binding](fixtures/language/methods/rebind_references.cr)
and [hierarchy](fixtures/language/methods/type_edges.cr) examples change
a receiver or superclass while keeping the query position fixed.

[Recovery examples](fixtures/recovery) change a complete expression and
append an unfinished statement in one edit. The cursor stays in the
complete prefix. The [recovery spec](spec/recovery_spec.cr) requires the
prefix to parse and the entire edit to fail parsing. The verifier compiles
the prefix separately. The server sees the actual unfinished text and must
update its answer to earn a freshness pass.

Run `crystal run tools/verify_errors.cr` to check the [negative examples](fixtures/errors).
Each must fail compilation at the marked line and compile after the
specified repair. The verifier checks that an expected quick fix produces
the same repaired buffer. It never compiles server-provided edits.
The [deprecation example](fixtures/language/macros/deprecation.cr) deliberately
emits a warning during language verification.

`tools/verify_language.cr` also checks `fixtures/projects/file_privacy` as a two-file program.
It verifies four inferred types, then tries each hidden name from the
caller's `completion.visible` markers separately, with and without `::`.
Each build must fail at the attempted access and identify the hidden name.
As a control, it removes `private` from just those declarations in a
temporary copy and requires the same lookups to compile. The two files'
same-named helpers stay private. To isolate this check:

```sh
crystal run tools/verify_language.cr -- --privacy-only
```

The verifier also compiles identical source with `--cross-compile --target`
for each triple in `protocol/targets/types.json`. It checks the platform
and processor types separately. This verifies compile-time branch selection;
linking and execution on the target are outside the check. To run only these builds:

```sh
crystal run tools/verify_language.cr -- --targets-only
```

## LSP

See the [marker reference](README.md#assertions) for the scored methods.
Capability checks use the initialization response. The client uses UTF-16,
opens clean buffers, sends full or incremental changes, closes documents
and performs shutdown and exit. Those lifecycle operations enable the
tests; they do not earn separate points.

The suite samples editor behavior across the language reference. It does
not exhaust every combination of syntax, target, compiler version or
standard-library overload. The LSP does not prescribe Crystal-specific
hover formatting, hint preferences, or the precise set of suggested
completions. A failed expectation is not by itself a protocol violation.

Four checks answer different questions:

* `--validate` checks the annotated Crystal fixtures and the example payloads
  for all 69 requests and 26 notifications in the local LSP 3.18 model.
  This includes server callbacks, notebook synchronization, cancellation,
  progress, file operations and dynamic registration. No server runs.
* `--wire` checks response shapes for up to 47 requests, including formatting,
  diagnostics, code actions, links, colors, inline values and item resolution.
  It also observes recognized messages sent by the server during requests.
  See [protocol examples](protocol/README.md) for the categories and limits.
* `--check` scores semantic answers, including both directions of the call
  and type hierarchies, [push diagnostic updates](fixtures/projects/push),
  [document pulls](fixtures/projects/document_diagnostics) with cached
  unchanged answers, related documents and streamed reports,
  [workspace diagnostic pulls](fixtures/projects/workspace_diagnostics)
  with partial results, previous IDs, cross-file repair and undo,
  [formatting](fixtures/protocol/formatting.cr) and
  [quick-fix edits](fixtures/projects/quick_fix). [Links](fixtures/projects/links)
  and [lenses](fixtures/projects/lenses) accept eager or resolved items.
  A lens checks command availability, without executing the command or
  prescribing a particular action. [Colors](fixtures/protocol/colors.cr)
  cover RGBA values, source ranges and replacement text. The suite also
  checks unsaved changes and undo for require targets and detected colors.
  [Completion documentation and workspace symbol locations](fixtures/protocol/search_items.cr)
  exercise eager and lazy results. [Linked editing](fixtures/protocol/linked.cr)
  checks heredoc delimiters from either end. [Moniker comparisons](fixtures/protocol/monikers.cr)
  distinguish same-named methods on different types and check
  [cross-file identity](fixtures/projects/monikers). These optional editor
  behaviors are examples; LSP does not prescribe which Crystal constructs
  support linked editing.
  [Inline providers](fixtures/protocol/inline.cr) cover explicit and automatic
  completions, UTF-16 offsets and local values at top level and inside a
  method. The checks use a synthetic frame; debugger integration and the
  evaluation of arbitrary expressions remain outside the suite.
  [On-type and pre-save formatting](fixtures/protocol/format_events.cr)
  compare resulting source after a closing parenthesis, a newline or a
  manual save request. A [clean file](fixtures/protocol/save_clean.cr)
  checks that a save proposal preserves already formatted code.
  Token deltas cover an unchanged buffer, a [number becoming a string](fixtures/protocol/token_literal.cr)
  after a non-BMP character, and a [comment becoming arithmetic](fixtures/protocol/token_comment.cr).
  Both edits include undo. Full replacements and integer-array edits are
  judged by the decoded token kind at the cursor, independent of edit size.

* [`--behavior`](README.md#startup-and-consistency) reports startup and
  consistency separately from the score. It reuses the [six edit cases](fixtures/language/edits)
  and [nilable calls](fixtures/language/methods/nilable_shorthand.cr).
  The [navigation example](protocol/behavior.cr) checks the first, middle
  and last characters of a local use, excludes an unrelated binding and
  verifies follow-up queries after rename and a line shift.

* `--lifecycle` exercises registration and unregistration for workspace
  folders, file operations, watched files and notebook synchronization.
  It checks symbol discovery across two roots, eviction after removing
  a folder without deleting its files, and retention of the original root.
  [Refresh fixtures](protocol/refresh) compare diagnostics, semantic tokens,
  inlay hints, code lenses, folding ranges and inline values before and after
  an edit when the server requests a refresh. Inline values use a synthetic
  stopped frame.
  The [virtual document](protocol/content) scenario tests
  `workspace/textDocumentContent` and its URI-specific refresh callback
  for providers opting into the `crystal-fixture` mirror scheme.
  [Configuration fixtures](protocol/configuration) check scoped compile
  flags, cached values and isolation between two open documents using
  `workspace/configuration` and `workspace/didChangeConfiguration`.
  [Work-done progress](protocol/progress.json) covers server-created
  tokens, interleaved notifications, ordering and cancellation races.
  Request-specific `workDoneToken` progress remains untested.
  [Trace fixtures](protocol/trace.json) check `$/setTrace` changes and
  `$/logTrace` payloads at each level, including reduced verbosity and
  disabling tracing. Ordinary window logs are independent of trace output.
  [Window messages and telemetry](protocol/messages.json) cover all five
  message types, prompt dismissal, action identity, optional fields and
  opaque telemetry values. Live runs never select actions or forward telemetry.
  [Document display](protocol/show_document.json) exercises local URI
  spellings, UTF-16 selections, focus and refusal of external targets.
  The headless client simulates display using known fixture snapshots.
  [Workspace edits](protocol/apply_edit.json) use these same in-memory
  snapshots to check equivalent edit formats, version mismatches,
  transactional rollback, failure indices and refusals.
  [Lifecycle scenarios](protocol/README.md#lifecycle-scenarios) compare
  observable symbol changes and report unavailable evidence separately.

Live checks apply proposed edits only in memory. They do not execute commands
or simulate every server callback. A valid edit
shape alone says nothing about whether the edit preserves Crystal semantics.
