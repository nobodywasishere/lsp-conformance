# Microlite 0.45.0 improvement plan

Work in [Microlite](https://github.com/nobodywasishere/microlite). Start by reproducing LavinMQ probe 72, then trace crystal-db probes 16 and 184 through the same generic receiver. Capture a memory profile before changing inference or caching.

The goal is to beat both Marmennill modes on the same workloads while keeping editor operations safe and reducing memory use. Pursue 100% on answers supported by the workspace. Document any expectation that depends on extra compiler inputs.

## Scorecard and release goals

These results use the default configuration on LavinMQ, Kemal and crystal-db. GitHub returned 404 for the fourth corpus, Marmennill itself. All published comparisons below use only the three shared projects. The two Microlite 0.45.0 runs agreed on every probe status.

| Measure | Microlite 0.45.0 | Marmennill lightweight | Marmennill compiled | Proposed next release |
|---|---:|---:|---:|---:|
| Definition | 94/105 | 95 | 102 | |
| Type definition | 59/75 | 62 | 69 | |
| Hover | 65/105 | 78 | 89 | ≥95/105 (90% goal) |
| References | 45/60 | 47 | 49 | |
| Completion | 67/75 | 65 | 71 | |
| Rename | 31/45 | 32 | 32 | |
| Inlay hints | 21/45 | 24 | 33 | ≥36/45 (80%) |
| Steady, all seven features | 382/510 | 403 | 445 | ≥459/510 (90%) |
| Unsaved edits | 43/60 | 50 | 58 | ≥57/60 (95%) |
| Steady plus edits | 425/570 | 453 | 503 | ≥516/570 |
| Opening, scored separately | 45/60 | 48 | 48 | ≥54/60 (90%) |

Opening repeats 60 steady queries. Count each project once, with crystal-db in default mode. The explicit `src/db.cr` run is a control. Its statuses matched default on 0.45.0. Marmennill's disk cache run scored 53/60 opening and matched compiled totals on steady and edits.

* [ ] Gain 29 net hits to pass lightweight, then 79 net hits from baseline to pass compiled on the combined measure. Report each phase separately too.
* [ ] Keep crashes and timeouts at zero. Check per-probe regressions even when totals rise.
* [ ] Reduce mean peak process-tree RSS from 208.1 MB to at most 160 MB on the same host. Track latency alongside memory.

Of 510 steady probes, both Microlite and compiled Marmennill answered 369 correctly. Marmennill alone got 76, Microlite alone got 13, and both missed 52. Protect those 13 Microlite wins. Of the 76 opportunities, 26 are hovers, 13 hints, 13 type definitions, 10 definitions, seven completions, five references and two renames.

## Work queue

Probe numbers below are **one-based within each project's v1 JSON file**. They are distinct from LSP request IDs and source lines. Use the index at the end for full coverage. Code paths are starting points from the Microlite checkout at `cd01de7`. Confirm the cause with a reduced test before changing code.

### P0 — Recover the completion regression

* [ ] Reproduce LavinMQ 72 at `src/lavinmq/mqtt/retain_store.cr:74`, on `unless msg_file_segments.empty?`. Both 0.42.3 and 0.44.1 offered `empty?`. The 0.45.0 list was incomplete and missed it.
* [ ] Compare the receiver type, member candidates and final completion list between releases. Check filtering and truncation in `crates/ide/src/completion/members.rs` and `crates/ide/src/completion.rs`. Add a small collection example and an unrelated receiver as a negative control.
* [ ] Recover the hit without dropping any existing completion hits. Recheck Kemal 17 (`file.size`), LavinMQ 91 (`try`) and crystal-db 104 (`build`).

### P0 — Resolve types across calls

40 steady hover misses include 14 parameters and 13 calls. Start with `crates/semantics/src/analysis/inference.rs` and `crates/ide/src/hover.rs`.

| Probe | Expression | Observed | Expected |
|---|---|---|---|
| LavinMQ 47 | `frame` at `src/lavinmq/amqp/client.cr:1043` | `_` | `AMQ::Protocol::Frame::Queue::Purge` |
| LavinMQ 139 | `clean_session` | `_` | `Bool` |
| LavinMQ 28 | `routing_key` | `~String` | `String` |
| Kemal 36 | `env.response` | `Response` | `HTTP::Server::Response` |
| Kemal 50 | `env.request.headers` | `Headers` | `HTTP::Headers` |

* [ ] Trace the call sites that constrain untyped parameters. Test overload selection, implicit returns, block results and conditional assignment. Add a second caller with a different type to catch over-specialization.
* [ ] Check whether namespace information is lost during resolution or only at presentation. Exercise two distinct types with the same short name.
* [ ] Investigate uncertainty at its source. Nine steady hovers, six hints and four edited hovers would match if the scorer ignored `~`. Keep the marker whenever the evidence is partial. Add tests for both proven and unresolved values.

### P0 — Carry generic substitutions through fields and blocks

* [ ] Start with crystal-db 16 in `src/db/pool.cr:117`. Hover reports `Set(T)` for `@idle`. The sampled instantiation expects `Set(DB::Connection)`. Probe 184 assigns that field to a new local in an unsaved buffer and shows the same gap.
* [ ] Follow the receiver through `@total` (46), `@idle.first?` (40), `@factory.call` (75), `@cache.each` (74) and `delete(resource : T)` (115). Inspect `crates/semantics/src/analysis/generics.rs` and `crates/types/src/generics.rs`.
* [ ] Add a minimal example with two specializations of the same generic, an inherited method, a yielded value and a Proc return. Verify hover, hints, type definition and completion agree. Change one specialization and undo it. The other must stay unchanged. Preserve a type parameter or union where no single substitution is justified.

### P0 — Locate and reduce the memory increase

* [ ] Profile release builds before and after each change. Capture allocations after opening, steady queries, repeated edits, undo and close. Separate live allocations from allocator-retained pages. RSS alone cannot establish a leak.
* [ ] Compare index size, graph and type caches, source copies and retained document versions. Inspect `crates/index/src/cache.rs`, `crates/server/src/server/graph_cache.rs` and `crates/types/src/cache.rs`. These are hypotheses. Rank them by measured retained bytes.
* [ ] Start on LavinMQ for the largest absolute increase and Kemal for the largest proportional increase. Repeat a fixed edit/undo cycle and check whether memory stabilizes. After any eviction or sharing change, rerun all phases and compare p50/p95 latency and correctness.

### P1 — Improve assignment hints and navigation

* [ ] Of 24 hint misses, 19 had nonempty responses and five were empty. Check the inferred type and the exact identifier-end position in `crates/semantics/src/analysis/hints.rs`. Cover LavinMQ 20 (`copy = super`), 51 (`File.join`), Kemal 20 (conditional reassignment) and crystal-db 132 (block return).
* [ ] Investigate the 11 definition and 16 type-definition misses in `crates/ide/src/navigation.rs`. Follow shorthand receivers and Proc targets in Kemal 80 (`@config.extra_options.try &.call(opts)`), LavinMQ 118 (`@replicator.try &.replace_file path`) and crystal-db 86 (`@total.each &.close`).
* [ ] Compare dispatch targets with declarations on crystal-db 30, 57 and 64. Test a concrete implementation alongside an abstract declaration. Retain valid alternatives when several targets are possible.

### P1 — Resolve references before widening rename

* [ ] Reproduce missing uses in LavinMQ 147 (`mark_dirty`) and crystal-db 41 (`commit`). Investigate 24 extra source sites for Kemal 18 (`config`). Compare receiver identity, scope, overloads and reopened declarations.
* [ ] Review all 14 rename misses. Seven refused ambiguous declarations and four refused unresolved references. Start with LavinMQ 19 and Kemal 51, where compiled Marmennill succeeded. Preserve refusal when a rename is unsafe.
* [ ] Audit the three returned edit sets. Against the benchmark, LavinMQ 52 (`Envelope`) has 28 extra source sites, Kemal 89 (`error_handlers`) six, and crystal-db 80 (`Transaction`) twelve. Verify each disputed site manually. The scorer considers source ranges under `src/`; a real editor may also need spec or other workspace edits.
* [ ] Check `crates/semantics/src/analysis/references.rs` and its `rename.rs` alongside `crates/server/src/server/references/rename.rs`. Apply edits in a temporary workspace. Requery definitions and references, verify unrelated names are untouched, then undo.

### P2 — Distinguish stale answers from missing semantics

* [ ] Classify all 17 edit misses. Sixteen are hovers and one is a definition. Nine insert locals and eight shift source. Compare the original, unsaved edit, identical edited text opened in a fresh process, and undo.
* [ ] Check crystal-db 175. After a comment shift, `prepared_statements?` resolves to `src/db/session_methods.cr:15` instead of `src/db/database.cr:57`. Determine whether the same dispatch error occurs in a fresh process before changing invalidation.
* [ ] All 15 opening misses also failed steady. Fix the shared semantics first and remeasure opening separately. Keep the original request order, deadlines and progress handling.

## Memory baseline

Each cell shows **parent RSS after steady queries / peak process-tree RSS**, in decimal MB. Local figures average two sequential macOS ARM64 runs. Published figures are single Linux x86-64 runs. Use local comparisons to assess changes between releases.

| Server and host | LavinMQ | Kemal | crystal-db default |
|---|---:|---:|---:|
| Microlite 0.42.3 published | 169.2 / 169.3 | 100.0 / 100.0 | 112.2 / 113.0 |
| Microlite 0.42.3 local | 178.4 / 178.8 | 122.2 / 122.2 | 132.4 / 133.3 |
| Microlite 0.44.1 local | 193.1 / 193.4 | 133.9 / 133.9 | 142.3 / 142.7 |
| Microlite 0.45.0 local | 259.9 / 260.0 | 187.2 / 187.2 | 176.9 / 177.0 |
| Marmennill lightweight published | 430.0 / 468.3 | 113.2 / 123.6 | 122.9 / 123.7 |
| Marmennill compiled published | 404.2 / 1961.2 | 204.9 / 630.7 | 198.7 / 545.1 |
| Marmennill disk cache published | 413.1 / 1637.9 | 210.2 / 606.5 | 171.8 / 207.6 |

Mean local peak rose from 144.8 MB to 156.7 MB to 208.1 MB. The last increase was 32.8%. The configured crystal-db control averaged 160.8 MB peak on 0.45.0. Sampling every 25 ms can miss brief peaks and count shared pages more than once.

## Reproduce and report

Credit goes to Olle Marmenlind for [marmennill-lsp-bench and the published results](https://github.com/marmenlind/marmennill-lsp-bench/blob/b8bf7b40961a9c6e40eec440c594de98b490a8e1/benchmarks/RESULTS.md). Use Crystal 1.22.3, v1 probes, seed `20261217`, and the pinned checkout below. The measured Microlite binary identified itself as 0.45.0 over LSP. Its SHA-256 was `95a49129da6239d48ae7b8984530104ccfbc91f8caa38a0b6bba7d24bbe5dd12`.

The companion ZIP contains `probe-details.csv` (expectations, answers and competing statuses), `memory.csv`, the local JSON runs and `rss.py`. The latter adapts the upstream monitor to macOS using `ps` and skips the Linux Markdown formatter. JSON scoring is unchanged.

From the Microlite checkout, build the candidate and prepare a fresh benchmark checkout. On macOS set `HANDOFF_DIR` to the absolute directory containing the extracted sampler.

```sh
set -eu
cargo build --release --locked --bin microlite
binary="$PWD/target/release/microlite"
out=$(mktemp -d)
echo "$out"
git clone https://github.com/marmenlind/marmennill-lsp-bench.git "$out/bench"
cd "$out/bench"
git checkout --detach b8bf7b40961a9c6e40eec440c594de98b490a8e1
sh benchmarks/setup_corpora.sh lavinmq kemal crystal-db
runner=benchmarks/run_benchmarks.py
if [ "$(uname -s)" = Darwin ]; then
  runner="${HANDOFF_DIR:?Set HANDOFF_DIR to the extracted directory}/rss.py"
fi
for run in 1 2; do
  for project in lavinmq kemal crystal-db; do
    PYTHONPATH=benchmarks python3 "$runner" --project "$project" \
      --server "microlite=$binary" --output "$out/$run-$project.json"
  done
done
```

* [ ] Check source, fixture and probe hashes against `benchmarks/results/0.21.0.json`. Verify the binary hash, clean shutdown, session failures, timeouts and crashes. Preserve both runs and list any status variation.
* [ ] Compare by project, configuration, phase and probe ID. Report gains and losses separately. Keep default and configured runs separate and retain the same sampling method for memory comparisons.
* [ ] Add reduced tests in Microlite for each confirmed issue. Run the affected tests and the workspace suite. Keep changes small and use the `Generated-by: GPT-6.3 Astra` trailer on agent commits. Leave unrelated local work intact.
* [ ] Run this repository's independent checks with the candidate first on PATH. From the lsp-conformance root, run `crystal run src/main.cr -- --check microlite` and `crystal run src/main.cr -- --behavior microlite`. Keep any new fixtures server-neutral.

**Fairness check.** Compiler sampling uses drivers that the language servers never receive. Nine distinct misses explicitly expect a `DummyDriver` type in crystal-db (19, 33, 35, 49, 94, 102, 157, 164, 188). Both Microlite and compiled Marmennill miss them. Investigate which types the actual workspace supports. Keep these rows in the published comparison and explain any underdetermined expectations. Avoid project-specific guesses, suppressing valid workspace edits or weakening the scorer.

## Complete 0.45.0 miss index

The first eight rows cover 145 distinct misses. Opening repeats 15 of them. For example, LavinMQ 72 is element 71 in `benchmarks/probes/lavinmq.json` under `probes`. The other files are `kemal.json` and `crystal_db.json`.

| Feature or phase | LavinMQ | Kemal | crystal-db |
|---|---|---|---|
| Definition | 11, 65, 118, 130 | 80 | 30, 57, 64, 86, 110, 134 |
| Type definition | 34, 59, 63, 85, 97, 136, 151 | 129, 137 | 26, 40, 74, 78, 112, 115, 141 |
| Hover | 28, 46, 47, 48, 64, 70, 99, 102, 139, 146, 168 | 1, 36, 37, 50, 69, 79, 85, 92, 106, 109, 116, 140 | 13, 16, 23, 24, 33, 42, 45, 46, 55, 61, 94, 102, 108, 146, 147, 148, 152 |
| References | 26, 78, 116, 147, 158 | 18, 82, 121, 154 | 18, 41, 105, 128, 165, 167 |
| Completion | 72, 91, 135 | 17, 93 | 104, 109, 140 |
| Rename | 19, 38, 52, 77, 98 | 51, 89, 97, 164 | 8, 63, 80, 121, 126 |
| Inlay hints | 20, 51, 54, 61, 126 | 20, 61, 77, 100, 152, 156, 168 | 10, 19, 32, 35, 49, 75, 79, 116, 119, 132, 157, 164 |
| Unsaved | 172, 174, 175, 176, 181, 184, 186 | 175, 185 | 172, 175, 176, 183, 184, 186, 188, 190 |
| Opening | 28, 46, 47, 48 | 1, 36, 37, 50 | 13, 16, 23, 24, 30, 33, 42 |
