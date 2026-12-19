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
