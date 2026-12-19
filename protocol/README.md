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
