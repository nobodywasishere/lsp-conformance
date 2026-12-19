# Crystal LSP conformance

Run the same annotated Crystal files against language servers over stdio.
This prototype checks hover and Go to Definition. It uses only the Crystal
standard library (tested with Crystal 1.22.3 on macOS).

From the repository root:

```sh
crystal run src/main.cr                       # all installed servers
crystal run src/main.cr -- microlite lattice  # selected servers
crystal spec                                 # test the harness
```

`servers.json` maps names to executable and argument arrays. Add binaries
to `PATH` or use absolute paths in the config. For sibling checkouts:

```sh
PATH="$PWD/../liger/bin:$PWD/../crystalline/bin:$PATH" crystal run src/main.cr
```

Only run trusted servers and fixtures: language servers may execute code.
Each server gets a fresh temporary copy of the fixtures in one workspace.
Server logs go to stderr. Missing executables are skipped by default.
An explicitly requested missing server, a failed session, or no completed
runs gives a nonzero exit code. Failed expectations are reported without
failing the command. A request timeout (10 seconds) ends that server's run.

## Add a check

Add a `.cr` file under `fixtures/`. Place the caret under the character
to query. Consecutive markers refer to the same source line.

```crystal
answer = 42
puts answer
#    ^ hover: Int32
#    ^ definition: 1
```

Use spaces for alignment. Marker lines become blank lines before the
server reads the file. The runner converts columns to UTF-16 offsets.

- `hover` checks for the literal text with word boundaries anywhere in
  the hover, including documentation. This can match an unrelated type.
- `definition` expects every returned location to start on the given
  one-based line of this file. Columns are ignored.
- **Missing** means null or empty. **Wrong** means a nonempty response
  failed the check. **Unsupported** means the capability wasn't advertised
  at initialization. Dynamic registration isn't handled.

## Reading the tables

The first table scores one full pass over the fixtures. **Init** measures
launch through the `initialize` response. **First query** starts at the first
`didOpen` and ends at the first supported query's response. This captures
indexing that blocks that answer. Background indexing can continue afterward.

The second table excludes that first pass. Documents stay open for two phases:

- **Warm:** repeat the suite 16 times without changing the documents.
- **Edit:** repeat it 16 more times, timing each `didChange` through the
  following query response. Alternate inserting and removing a leading blank
  line. Shift cursors and expected definition lines accordingly. Use full or
  incremental changes as advertised. Servers without change support get no
  edit samples. The shift can expose stale locations; it doesn't change types.

Each phase shows passing responses over attempted queries and nearest-rank
p50, p95 and p99 across all responses, including wrong and empty answers.
Seven supported checks yield 112 samples per phase.

Peak RSS is the largest `ps` sample taken roughly every 100 ms and at the end.
End RSS is sampled after sending `didClose`, before shutdown. Both measure
only the server process. Short spikes can be missed.

These small fixtures are smoke tests. Timings depend on caching, machine load
and the features each server supports.
