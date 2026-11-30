# Benchmarks — labeling throughput across the kaleidl fleet

One identical workload on every runtime: load the **ISO/IEC label style
profile** (the MN 112 golden profile, both realizations —
`profiles/iso_iec_label_style.yaml` and `profiles/iso_iec_label_style.lml`),
then **label** the committed synthetic document tree (`tree.json`, 455
elements, 294 of them labeled: 3 annexes x 10 clauses with subclauses,
figures, subfigures, tables, formulas, lists, notes, examples, notes to
entry, footnotes and a numbered bibliography, in the golden-tree node
shape). The tree is deterministic; regenerate it with
`ruby bench/gen_tree.rb 3 10 bench/tree.json` and the bytes match.

Every reported run is the **best of 3** in-process loop groups after
warmup. The **sink gate**: each leg writes its label map
(`{element_id: [local, global], ...}`, sorted keys, compact JSON) and
all four legs must produce **byte-identical** sinks — a mismatch means
one engine labeled differently and the run is discarded. Each leg also
asserts its own YAML-vs-LML realization parity (same tree, both
realizations of the profile).

First recorded results — no kaleidl labeling numbers existed before
this table (2026-11-30, Apple M1 Max, macOS 14, best of 3):

| engine | labeling (labels/s) | label() (ms) | profile YAML (ms) | profile LML (ms) | RSS | startup wall* |
|---|---|---|---|---|---|---|
| kaleidl-ts 0.1.3 | 571,719 | 0.514 | 0.85 | 18.1 | 122 MiB | 0.34 s |
| kaleidl-rs 0.1.2 | 479,439 | 0.613 | n/a† | 15.5 | 25 MiB | 0.12 s |
| kaleidl-py 0.1.2 | 103,985 | 2.83 | 40.7 | 14.4 | 47 MiB | 0.53 s |
| kaleidl-ruby main | 2,246 | 130.9 | 10.1 | 92.7 | 45 MiB | 16.9 s |

Sink: 294 entries, 11,650 bytes, md5
`6401ead0b6c24c5f04467b9770507453` identical across all four engines.

\* startup wall = interpreter/runtime boot + profile load + first
label() + exit, `time` on a 1-iteration run. The ruby figure is
dominated by the `require "lutaml/model"` chain (13-15 s measured
alone: `time ruby -Ilib -e 'require "lutaml/model"'`).

† kaleidl-rs 0.1.2 exposes no public YAML profile loader (LML only, so
its throughput leg labels the LML-loaded profile; the other engines
label the YAML-loaded profile and assert LML parity internally).

## Reading the table

- **kaleidl-ruby is the reference and the outlier**: 58x slower than
  kaleidl-ts per label. It is not the walk — it builds **all 15
  default-sequence Lutaml models fresh on every sequence lookup**
  (`lib/kaleidl/sequences/registry.rb` `defaults`/`lookup`, called from
  `lib/kaleidl/runtime/resolver.rb` for every labeled element). A
  /tmp-patched run with a cached registry drops 130.9 ms -> 14.6 ms per
  label (~89% of the whole run). The residual is Lutaml-model
  instantiation of the result `Label` objects. Cold start is dominated
  by the lutaml-model require chain.
- **kaleidl-ts edges kaleidl-rs on steady-state labeling** (0.51 vs
  0.61 ms): the rs engine allocates per element — `Instance.clone()`
  (deep `serde_json::Value`) on every sequence lookup, `String` clone
  traffic in counters/plan entries (`src/lib.rs`). Stage timers
  (scratch copy): walk 61.5% (sequence advance 23.7%, parent
  resolution 14.4%), render 38.5%.
- **Profile loads are cheap everywhere except ruby's LML** (92.7 ms —
  the hand-written Ruby parser; the three ports share the parsanol
  artifact at 14-18 ms) and py's YAML (40.7 ms).

## Reproduce

```sh
# ruby (the reference gem checkout)
ruby -Ilib bench/run.rb bench/profiles/iso_iec_label_style.yaml \
  bench/profiles/iso_iec_label_style.lml bench/tree.json 100 10 /tmp/sink.ruby.json

# ts (from the kaleidl-ts checkout; tsx supplies TS loading)
cd ../kaleidl-ts && node --experimental-strip-types --import tsx \
  ../kaleidl/bench/run.mjs ../kaleidl/bench/profiles/iso_iec_label_style.yaml \
  ../kaleidl/bench/profiles/iso_iec_label_style.lml \
  ../kaleidl/bench/tree.json 300 30 /tmp/sink.ts.json

# python (KALEIDL_PY points at the kaleidl-py checkout)
KALEIDL_PY=../kaleidl-py python3 bench/run_py.py \
  bench/profiles/iso_iec_label_style.yaml \
  bench/profiles/iso_iec_label_style.lml bench/tree.json 200 20 /tmp/sink.py.json

# rust (bench/rs depends on the sibling kaleidl-rs checkout — the
# standard org clone layout has all four repos side by side)
cd bench/rs && cargo run --release -- \
  ../../profiles/iso_iec_label_style.lml ../../tree.json 3000 300 /tmp/sink.rs.json

# the gate: all four sinks must be byte-identical
md5 /tmp/sink.ruby.json /tmp/sink.ts.json /tmp/sink.py.json /tmp/sink.rs.json
```

Iterations differ per engine (100/300/200/3000) to keep group times in
a comparable range; the metric is time per label() divided out, so the
counts don't affect the comparison.

RSS was measured with `/usr/bin/time -l <same command>` (macOS
`maximum resident set size`, bytes).

## Known measurement notes

- Profile provenance: `profiles/iso_iec_label_style.yaml` is the
  kaleidl-ts/kaleidl-rs/kaleidl-py shared vectors copy (identical bytes
  in all three ports); `profiles/iso_iec_label_style.lml` is its LML
  realization (identical bytes in the three ports). The **reference
  gem's** `spec/fixtures/iso_iec_label_style.lml` is a DRIFTED older
  revision — pairing it with the current YAML fails the parity gate
  (annex-clause global templates: `Clause A.4` vs `A.4`); the bench
  ships the ports' synced pair.
- The rust leg's engine dep is a path dependency on the sibling
  `kaleidl-rs` checkout; the bench is not part of the gem build
  (rake's default task is :spec) and never publishes.
- ruby/py/ts label the YAML-loaded profile and assert LML parity
  inside the leg; rs labels the LML profile. Realization equivalence is
  what the sink gate (and the golden spec) assert.
- Ruby engine version: the checkout at bench commit time (post-gem
  rename, `Kaleidl` namespace). TS/RS/PY legs pin their sibling
  checkouts (kaleidl-ts 29f71d3, kaleidl-rs 9fa9090, kaleidl-py b0ec824).
