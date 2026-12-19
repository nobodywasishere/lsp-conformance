# Coverage and interpretation

The starting points are Crystal's [Syntax and Semantics reference](https://crystal-lang.org/reference/1.22/syntax_and_semantics/)
and the [LSP 3.18 specification](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/specification/)
and [request model](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.18/metaModel/metaModel.json).
The unit of scoring is one marker. `-v --validate` prints the current
distribution. Hover has many more examples than the other methods, so an
overall pass fraction weights type inference heavily.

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
| Truthiness, `if`, suffix and ternary forms, `unless`, negation, `&&`, `\|\|`, nil and type guards | [conditions](fixtures/language/flow/conditions.cr), [guards](fixtures/language/flow/guards.cr), [conditional edit](fixtures/edits/conditional.cr) |
| `case`, exhaustive `in`, implicit receivers, `while`, `until`, `next`, `break`, `select`, channels | [case](fixtures/language/flow/case.cr), [loops](fixtures/language/flow/loops.cr), [channels](fixtures/language/flow/channels.cr) |
| Requires, relative paths, wildcards, reopening and deduplication | [relative](fixtures/projects/relative), [wildcard](fixtures/projects/wildcard), [require once](fixtures/projects/require_once) |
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
| Compile-time flags and target-dependent branches | [flags](fixtures/language/macros/flags.cr); the LSP uses the server's configured target |
| C libraries, functions, `out`, `to_unsafe`, structs, unions, enums, variables, constants, opaque types, aliases, callbacks | [bindings](fixtures/language/bindings) |

`crystal run tools/verify_language.cr` checks each `fixtures/language/`
file independently with `crystal build --no-codegen`. Place `hover.type`
under the identifier in `p variable`. The tool inserts a compile-time
comparison of `typeof(variable)` and the expected type on that line.
Crystal only specializes reachable code, so call methods containing probes.
No executable is linked or run. Crystal macros can execute during compilation;
use trusted fixtures. The compiler check does not verify navigation labels.

For a separate target smoke test:

```sh
crystal build --no-codegen --cross-compile --target x86_64-unknown-linux-gnu fixtures/language/macros/flags.cr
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

Three checks answer different questions:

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
  [formatting](fixtures/protocol/formatting.cr) and
  [quick-fix edits](fixtures/projects/quick_fix). The token delta check requests a second result for
  an unchanged buffer; it accepts a full replacement or edits to the original
  integer stream. It does not test how small the delta is.

Live checks apply proposed edits only in memory. They do not execute commands, register file
watchers, open notebooks or simulate every server callback. A valid edit
shape alone says nothing about whether the edit preserves Crystal semantics.
