# Changelog

Notable changes to the kaleidl gem, newest first. The gem was published
as `ladl` from v0.1.0 through v0.1.5; at v0.1.6 it is renamed `kaleidl`
— LADL stays the name of the language it implements — and the version
line continues unbroken.

## [0.1.39] - 2027-01-02

### Fixed

- Leading-zero integers in LML are parsed as decimal, not octal
  (kaleidl/kaleidl#165): `lex_number` passed numeric tokens to
  `Integer()` without a base, so a zero-padded literal such as `008`
  raised `ArgumentError` and longer ones decoded as octal; it now
  passes base 10. Found by ruzzy fuzzing.

### Changed

- Dependency pins for the moxml 0.7 / lutaml 0.12 fleet move
  (kaleidl/kaleidl#167): add `moxml ~> 0.7` and move `lutaml` to
  `~> 0.12` (was `~> 0.12.85`). Fresh resolution picks lutaml 0.12.90,
  moxml 0.7.1 and canon 0.4.0; `rhoella`, `rhoella-cldr` and `precono`
  floors are unchanged.
- Release provenance (kaleidl/kaleidl#160): the signed release now also
  attests the tagged source snapshot and attaches
  `kaleidl-<version>.intoto.jsonl` beside `SHA256SUMS` and its Sigstore
  bundle (`gh attestation verify`).
- CI: coverage, bundler-audit and testsuite jobs default to Ruby 4.1
  (kaleidl/kaleidl#164), and the ClusterFuzzLite base-builder-ruby image
  is pinned by digest (kaleidl/kaleidl#159).

## [0.1.38] - 2027-01-02

### Fixed

- LML parser exceptions found by ruzzy fuzzing
  (kaleidl/kaleidl#155): `lex_number` called `Integer("-")` on a bare
  minus and raised `ArgumentError`, and `parse_body_entry` called
  `casecmp?` on a number token in an attribute-name position and raised
  `NoMethodError`; both now raise `Kaleidl::ParseError`. Valid negative
  integers and identifiers are unchanged.

### Changed

- Dependency floors refreshed to the current published versions
  (kaleidl/kaleidl#157): `rhoella` `~> 0.3.109` (was `~> 0.3.107`),
  `rhoella-cldr` `~> 0.2.58` (was `~> 0.2.57`), `lutaml`
  `~> 0.12.85` (was `~> 0.12.82`). No other engine or API changes.
- Releases are signed (kaleidl/kaleidl#151): the `release-notes`
  workflow creates the GitHub Release from the matching CHANGELOG.md
  section and `sign-release` attaches the tagged source snapshot
  `kaleidl-<version>.tar.gz`, its `SHA256SUMS` and a keyless Sigstore
  `SHA256SUMS.sigstore.json` bundle to the Release.

## [0.1.37] - 2027-01-02

### Changed

- Tooling and CI only; no gem code changes. A hand-written
  `release-notes` workflow creates the GitHub Release for each `v*` tag
  from the matching CHANGELOG.md section (kaleidl/kaleidl#147), and
  `bench/rs/Cargo.lock` is refreshed against the current core —
  `serde_json` 1.0.158, `yaml_serde`/`libyaml-rs` replacing
  `serde_yaml`/`unsafe-libyaml`, `parsanol` 1.8.44
  (kaleidl/kaleidl#146).

## [0.1.36] - 2027-01-01

### Changed

- Dependency floors refreshed to the current published versions
  (kaleidl/kaleidl#143): `rhoella` `~> 0.3.107` (was `~> 0.3.83`),
  `rhoella-cldr` `~> 0.2.57` (was `~> 0.2.44`), `lutaml` `~> 0.12.82`
  (was `~> 0.12.48`). No engine or API changes; `bundle exec rspec`
  passes 496 examples on the refreshed dependency set.

## [0.1.35] - 2027-01-01

### Changed

- Fleet alignment: no engine or API changes in this release; the
  version follows the fleet's 0.1.33 line (kaleidl-rs, kaleidl-py and
  kaleidl-ts 0.1.33, kaleidl-ruby 0.1.44, kaleidl-testsuite v0.1.16).

## [0.1.34] - 2027-01-01

### Added

- Repository guide `AGENTS.md` (kaleidl/kaleidl#137).

## [0.1.33] - 2026-12-31

### Added

- JSON-LD label manifest export (kaleidl/kaleidl#134):
  `Runtime::Result#manifest_jsonld` projects the label manifest into the
  `kaleidl-label-manifest-jsonld/1` JSON-LD envelope — `@context`
  (`@vocab` `https://www.kaleidl.org/ns#`, `labels` an `@list`),
  `@type` `LabelManifest`, `schema` and `labels` — with one
  `ElementLabel` per manifest entry, in the manifest's order and under
  its rules, each carrying `element` (the element id) and the manifest
  record's own members (`assignment`, `reference`, `hierarchical`,
  `sequence_value`, `position`, `labeller_id` and `anchor`, null when
  absent) in a fixed key order; `anchor` doubles as a stable fragment
  identifier for standards-as-data addressing. An empty manifest still
  emits the envelope with `"labels": []`.
  `Result#manifest_jsonld_json` is the pretty-printed JSON (2-space
  indent) with a trailing newline and empty arrays and objects kept on
  one line (`[]`, `{}`), serialized byte-for-byte across Ruby versions
  (`json` 2.x on Ruby 3.1–3.3 renders them across lines while Ruby 4.x
  keeps them inline). `Runtime::Engine#manifest_jsonld` /
  `#manifest_jsonld_json` expose the last run's envelope, and the CLI
  prints it with `kaleidl label --format jsonld`.

### Changed

- Gemspec metadata refresh (kaleidl/kaleidl#134): `summary` ("Declarative
  document labeling and numbering engine (MN 112 / LADL)") and
  `description` rewritten, homepage set to `https://www.kaleidl.org`,
  and `homepage_uri`, `source_code_uri`, `changelog_uri`,
  `bug_tracker_uri` and `documentation_uri` metadata declared.

## [0.1.32] - 2026-12-31

### Added

- The `kaleidl` command line (kaleidl/kaleidl#128): `exe/kaleidl` and
  `Kaleidl::CLI` over the pure-Ruby API, matching the other runtimes'
  command lines (the gemspec ships the executable). Subcommands: `label`
  (`--format json|text|manifest`, `--catalog`, `--compiled`), `verify`,
  `compile`, `to-lml`, `validate`, `lint` (`--format text|json|sarif`,
  `--sarif`; SARIF through `Precono.to_sarif`), `diff` (`--format
  text|json`, comparing anchors), `lint-document` (`--format
  text|json|sarif`), `profile list` (`--json`), `init CONVENTION`
  (`--format lml|yaml`, `--out`), `version` and `help`.
- Label manifest (kaleidl/kaleidl-rs#85, anchor since #136):
  `Runtime::Result#manifest` returns every labeled element's full record
  keyed by element id in document order — `assignment`, `reference`,
  `hierarchical`, `sequence_value`, `position`, `labeller_id` and
  `anchor` (null when absent) — with `Result#manifest_json` as
  pretty-printed JSON and `Label#manifest` as one label's record;
  `Runtime::Engine#manifest` / `#manifest_json` expose the last run's
  manifest, and `#labels_by_element_id` (alias `labels`) /
  `#anchors_by_element_id` the last run's maps.
- Incremental relabel (kaleidl/kaleidl-rs#91):
  `Runtime::Engine#relabel(path, subtree)` replaces the subtree at a
  child-index path (an empty path replaces the root) and rebuilds the
  labeling over the edited tree — the result equals a full `label` of
  the edited tree, anchors included, and chains; the engine edits its
  own tree snapshot (the caller's tree is not mutated). A relabel
  without a completed `label()` (or after `label_report`) and a path
  not in the labeled tree raise `Kaleidl::Error`.
- Compiled profile (kaleidl/kaleidl-rs#86):
  `Kaleidl::COMPILED_PROFILE_SCHEMA` (`kaleidl-profile-compiled/1`),
  `Kaleidl.profile_to_compiled(profile)` / `Profile#to_compiled` write
  the compact JSON envelope of `{name, type, properties}` instances (the
  core's bytes, references as `{"ref": Name}` mappings) and
  `Kaleidl.load_profile_compiled(source)` loads it through the loaders'
  validation (foreign schema tags, malformed caches and unresolved
  references are refused).
- Convention profile library (kaleidl/kaleidl-testsuite#121):
  `lib/kaleidl/conventions.json` embeds the testsuite's
  `data/conventions.json` (`kaleidl-conventions/1`, seven conventions),
  and `Kaleidl::Conventions` (`SCHEMA`, `Convention`, `all`, `ids`,
  `find`) backs `kaleidl profile list` and `kaleidl init`.
- Metanorma flavor profile library (kaleidl/kaleidl-testsuite#133,
  kaleidl/kaleidl#130): `lib/kaleidl/flavors.json` embeds the
  testsuite's `data/flavors.json` (`kaleidl-flavors/1`, 36 flavors), and
  `Kaleidl::Flavors` (`SCHEMA`, `Flavor`, `all`, `ids`, `find`) exposes
  them as frozen records. The CLI lists them with `kaleidl profile list
  --flavors [--json]` (whitespace runs in multi-line descriptions
  collapsed to single spaces in the text listing; raw descriptions in
  JSON; `--conventions` selects the convention library explicitly and
  the two flags are mutually exclusive) and initializes a profile with
  `kaleidl init --flavor ID [--format lml|yaml] [--out FILE]` (an
  unknown id exits 2 naming the valid ids; `init` takes either a
  convention argument or `--flavor`, not both).
- `kaleidl label-report` (kaleidl/kaleidl#131): the CLI form of the
  error-tolerant labeling (`Runtime::Engine#label_report`) — prints the
  conformance report `{labels, anchors, errors}` as pretty JSON with a
  trailing newline matching the testsuite's
  `vectors/expected/label-report.json`, or with `--format text` one
  `<id><TAB><assignment><TAB><reference><TAB><anchor>` line per labeled
  element then one `error<TAB><element><TAB><code><TAB><message>` line
  per error. Takes `--catalog FILE` and `--compiled` like `label`, exits
  0 even when errors are present, 2 on usage errors and 1 on load
  failures.
- `Profile#==` / `eql?` / `hash` compare the loader's instance data, so
  the LML, YAML and compiled realizations of the same profile compare
  equal; `Kaleidl.version` reports the gem/engine version; and
  `Kaleidl::YamlLoader.load_instances` builds a profile from an
  `{name, type, properties}` instance list (shared with the compiled
  cache).

### Fixed

- `Runtime::Result#manifest_json` renders an empty manifest as `{}`
  followed by a newline on every Ruby version (Ruby 3.1–3.3's
  `JSON.pretty_generate({})` is `"{\n}"`), matching the core's
  `Result::manifest_json`.

## [0.1.31] - 2026-12-31

### Added

- Anchors (kaleidl/kaleidl-rs#136, kaleidl/kaleidl#124): a `Labeller`
  accepts an optional `anchor` inline template pattern string, declared
  through the lutaml-model attribute mapping and preserved by the LML
  and YAML loaders and `to_lml`. The anchor renders after the local
  label with the local template's bindings (`%n`, `%pn`, `%h`,
  `%parent`, `%self`, `%target…`, `{key}`) and is made unique per
  document in plan order by `base-2`, `base-3`, … suffixing; an empty
  rendering assigns no anchor. `Result#anchors_by_element_id`,
  `Label#anchor` (hash/JSON mappings emit `anchor` null when absent) and
  anchors recomputed fresh on every label run complete the surface.
- Document lint (kaleidl/kaleidl-rs#136, kaleidl/kaleidl#124):
  `Kaleidl.lint_document(tree)` returns `DocumentFinding` values
  (`code`, `severity`, `element`, `message`, with `to_hash`/`to_json`
  forms) in depth-first pre-order for the four rules
  (`missing_element_id`, `duplicate_element_id`, `self_target`,
  `dangling_target`); `Kaleidl.document_lint_diagnostics(findings)` maps
  them to `Precono::Diagnostic` values carrying the `kaleidl.element`
  metadata. The Precono profile fragment declares the four `KALEIDL_*`
  codes and the `kaleidl.element` extension.
- Error-tolerant labeling (kaleidl/kaleidl-rs#136, kaleidl/kaleidl#124):
  `Runtime::Engine#label_report(tree)` returns a `LabelReport` with the
  successful `result` and the `LabelError` records for elements that
  failed rendering or target resolution (planning failures yield an
  empty result and the single error); `LabelError#diagnostic` /
  `Kaleidl.diagnostic_for_label_error` map an error to a
  `Precono::Diagnostic` with the `kaleidl.element` metadata. Strict
  `label()` is unchanged.

## [0.1.30] - 2026-12-30

### Added

- Profile lint (kaleidl/kaleidl-rs#101, kaleidl/kaleidl#118):
  `Kaleidl.lint(profile)` / `Profile#lint` mirror the core's lint — the
  same five checks (`unreachable_instance`, `context_without_labeller`,
  `labeller_without_template` (error), `duplicate_labeller_id`,
  `sequence_shadows_builtin`), severities, messages and ordering.
  `Kaleidl.lint_diagnostics(profile)` returns the findings as
  `Precono::Diagnostic` values — the finding code mapped to its
  `KALEIDL_*` profile code and the finding's instance carried as the
  `kaleidl.instance` metadata — with a `Precono` `fix` on
  `unreachable_instance` (a safe deletion whose abstract `Location`
  names the instance by `symbol`); the diagnostics project to SARIF
  through `Precono.to_sarif`. The Precono profile fragment targets
  schema 0.3.0 and declares the five lint codes, the `kaleidl.instance` /
  `kaleidl.path` extensions and the `kaleidl.profile` channel with
  their classifications; diagnostics and channel events carry the
  `internal` classification.

## [0.1.29] - 2026-12-29

### Added

- Precono diagnostics and channels (kaleidl/kaleidl#114): the
  `precono` dependency; the `kaleidl` profile fragment
  (`Kaleidl.precono_profile` / `Kaleidl.precono_channels`, source
  `kaleidl`, the `KALEIDL_*` codes and the declared `kaleidl.profile`
  channel); `Kaleidl::Error#diagnostic` / `Kaleidl.diagnostic_for(error)`
  as a `Precono::Diagnostic`; per-Ractor `Kaleidl.channel_logger`
  emitting `Precono::LogEvent` values to an installed handler
  (`NullHandler` by default) on profile load.

## [0.1.28] - 2026-12-28

### Added

- Cross-references (kaleidl/kaleidl-rs#103): a `ContentElement` may
  carry an optional `target` naming another element of the same content
  tree, and label templates read the target's label through the
  `%target` (reference), `%target_assignment` (assignment),
  `%target_h` (hierarchical) and `%target_parent` (carrier global)
  placeholders. Markers resolve recursively from the completed label
  map after the whole tree is labeled, so forward references and
  references across a collection's parts work alike; an unknown target,
  a cycle, `%target_h` on a target without a hierarchical label, and a
  placeholder on an element with no target raise
  `Kaleidl::ResolutionError`.
- LML modules (kaleidl/kaleidl-rs#87): a top-level `import "path"`
  adopts another LML file's instances (resolved relative to the importing
  file's directory, depth-first in file order; a diamond import loads
  once, a cycle is an error), and the `override` instance keyword prefix
  replaces the same-named imported instance at its position (same
  instance type required). `Kaleidl.load_profile` resolves imports; the
  root module adds `Kaleidl.load_lml_with_base(source, base_path)` and
  `ProfileLoader` adds `load_lml_file`, `load_lml_file_with_imports` and
  `load_lml_with_base`. `Kaleidl.load_lml(source)` has no base path and
  refuses imports and bare overrides with errors naming the construct.

## [0.1.27] - 2026-12-26

### Changed

- Dependency floor: `lutaml ~> 0.12.48`, the first lutaml release
  without the Ruby 4.1 platform gems built against 4.1.0-preview1 (ABI
  5) — those aborted on Ruby 4.1.0 final with "missing symbol called"
  (lutaml#1944, lutaml#1937). On Ruby 4.1, lutaml now resolves the
  `ruby` platform gem and compiles on install.
- README: the Ruby 4.1 darwin caveat updated — parsanol fixed it in
  1.8.21 (its darwin 4.1 bundles are clean); lutaml's Ruby 4.1 platform
  leg is withheld until the cross-build image carries Ruby 4.1.0 final
  (lutaml#1937, lutaml#1944).

## [0.1.26] - 2026-12-25

### Added

- Compatibility with code moving between the pure 0.1.22 line and the
  native 0.1.23+ runtime: `Kaleidl::Label#reference` aliases
  `global_value`, and the root module exposes `Kaleidl.load_lml(source)`
  / `Kaleidl.load_yaml(source)` delegating to `ProfileLoader`.
- `Kaleidl.publish_ractor_state!`: the gem's Ractor safety now names the
  Context split explicitly — global read-only content is built in the
  main Ractor and shared (rhoella's sealed package directories and native
  core, the shareable builtin data, and `Sequences::Registry.defaults`,
  now frozen once instead of rebuilt per call), while a run's profile,
  resolver and engine stay per-Ractor Context unless explicitly made
  shareable. Called at require; safe to call again.
- Worker-side profile loading on Ruby 4.1 requires the lutaml release
  carrying the lutaml/lutaml#1853 fix (0.12.47 — `Lutaml::Context.compile_global_state!`);
  the spec gate checks that API and the floor carries it, so
  `ProfileLoader.load_lml` / `.load_yaml` run in a worker Ractor on Ruby
  4.1.0 (the full suite passes on 4.1.0).

### Changed

- Ractor shareable results: a loaded profile is deep-frozen at load
  (`ProfileLoader` returns a `Ractor.make_shareable` profile), so
  `Ractor.shareable?(profile)` is true with no `make_shareable` step; a
  run's `Runtime::Result` is frozen when `Engine#label` completes and
  `Result#make_shareable` freezes the run's shareable closure — the
  result, its labels and the content elements they reference
  (kaleidl/kaleidl#100).
- Ruby 4.1.0 support: dependency floors raised to `rhoella ~> 0.3.83`,
  `rhoella-cldr ~> 0.2.44` and `lutaml ~> 0.12.47` (the current published
  versions; lutaml 0.12.47 ships the Ractor Context fix). README notes the
  Ruby 4.1.0 status and the darwin prebuilt-gem caveat (lutaml 0.12.47 /
  parsanol 1.8.20.7 darwin Ruby 4.1 bundles miss the rb-sys stable-API
  shim symbols; the source platform compiles clean).

## [0.1.25] - 2026-12-22

### Added

- Ractor support: `require "kaleidl"` calls
  `Rhoella.publish_ractor_state!` in the main Ractor (resolving rhoella's
  sealed package directories and seeding its native core), the builtin
  data and sequence registry caches are `Ractor.make_shareable`, and the
  renderer no longer touches `ENV` — so a profile hydrated in the main
  Ractor and made shareable labels a tree, including CLDR plural
  templating through rhoella, inside non-main Ractors. Specs cover
  shared-profile labeling, CLDR plural labels, sequential workers, and
  worker-side profile loading (`ProfileLoader.load_lml` / `.load_yaml`,
  which works with lutaml 0.12.31 or later).

## [0.1.24] - 2026-12-22

### Changed

- Version aligned to the fleet-wide 0.1.24 line (no functional change;
  the release carries the kaleidl-py parsanol 1.8.19.1 requirement bump).

## [0.1.23] - 2026-12-22

### Added

- `Kaleidl::Profile#to_lml` and `Kaleidl::Lml::Writer`: serialize a loaded
  profile back to a canonical LML document — `instance Name < Type`
  headers, `ref:(Name)` references, quoted strings, integers, arrays,
  inline blocks and multiline definition prose. The output parses back to
  the same instance data through `ProfileLoader.load_lml`, from either
  realization (kaleidl/kaleidl#84). `Lml::Instance` now records
  `reference_paths` alongside `references`.

## [0.1.22] - 2026-12-19

### Added

- `Labeller#parent_separator`: the separator written between the
  parent's hierarchical path and this labeller's own value, overriding
  the parent's `hierarchical_separator`; a figure labeller declares
  `"-"` so subfigures read "1-1".
- The pure-Ruby LML parser parses bare `true`, `false` and `null` as
  symbol references — matching the sealed grammar's value space (no
  boolean or null literals).
- The LML parser rejects a quoted `isa` type (the type is a bare
  identifier) and accepts the `instance` and `isa` keywords
  case-insensitively, matching the sealed `lml.parg` grammar; negative
  integers (descending sequence increments, condition thresholds) parse
  as numbers, the `definition` shorthand is limited to the `definition`
  key, `definition = "..."` is an ordinary assignment, inline blocks
  accept attributes only (an `isa` inside one is rejected), strings are
  single-line (a raw control character is rejected), and only `//` line
  comments are accepted (C-style block comments are rejected).
- LML profiles also accept the lutaml-lml `isa Type;` body statement
  form (quoted or bare instance names) through the unified sealed
  `lml.parg` grammar, alongside the MN 112 `instance Name < Type` and
  `Type "Name"` headers; a header `< Type` takes precedence and the
  last `isa` wins (ambiguity 11 resolved).
- CLDR cardinal plural categories in Fluent label catalogs: the reserved
  `_locale` catalog entry (default `"en"`) selects the locale's CLDR
  plural table, so a selector matches an exact value first, then the
  integer's category (`zero` / `one` / `two` / `few` / `many` / `other`),
  falling back to `*[default]`; the tables come from the sealed
  `rhoella-cldr` data package. A catalog value referencing an unknown
  message, a cyclic chain, or a chain past the nesting bound is a
  `ResolutionError` — the MN 112 "Label catalog messages" and "Error
  reporting" clauses.
- `CONTRIBUTING.md` and `SECURITY.md`.
- `Labeller#hierarchical_separator` and the `%h` hierarchical-path
  placeholder (MN 112 "Hierarchical paths"): the separator written
  between a labeller's value and a descendant's value when the
  hierarchical path extends it (default `.`), and the placeholder
  rendering that path. A lettered-part scheme declares `" "` and gets
  "A 1", "A 1.1" — the mixed ancestor join (kaleidl-ruby#28).
- `ContentElement#number`: explicit element numbers are used verbatim as
  the element's sequence value and chain into descendants' hierarchical
  labels; an all-digit number moves the counter, any other leaves it
  (`Label#position` stays nil for explicit-numbered elements).
- Built-in sequences, labeling formats and the default label vocabulary
  are configuration loaded from the shared runtime-independent
  `builtins.json` (mn112-builtins/1 SSOT), vendored byte-identical across
  the fleet; no sequence tables or format tables are hard-coded.

### Changed

- The Fluent catalog layer delegates to rhoella 0.3 (`rhoella ~> 0.3`,
  plus `rhoella-cldr ~> 0.2`): selectors and CLDR plural classification
  come from the rhoella engine, and the gem no longer carries the interim
  plural implementation.
- `lutaml ~> 0.12` replaces `lutaml-model ~> 0.8`; the realization
  round-trip specs un-pend the two lutaml-model gaps and run un-gated —
  lutaml 0.12.11 fixes the 0.12.9/0.12.10 default-materialization
  regression (lutaml/lutaml#1638).
- README: the sequence zoo documents the thirty-four built-in sequences
  (the fifteen published, the fifteen added by the merged amendments and
  the four national-standards character sequences), the
  conformance reference is kaleidl-rs, and the engine behavior notes cover
  error reporting and label catalogs with plurals.

### Fixed

- `ResolutionError` on cyclic catalog message references; the catalog
  nesting bound counts the entry pattern.

## [0.1.8] - 2026-12-09

### Added

- README sequence zoo: the registry's fifteen built-ins (kind, value
  space, vector coverage), the instance knobs and growth rules, the
  coverage gaps, and the spec-space candidates (#35).
- Realization round-trip spec: `to_lml`/`from_lml` plus
  `to_yaml`/`from_yaml` over every profile instance of the three
  fixtures, byte-stable and idempotent; the two lutaml-model gaps it
  pins (lutaml/lutaml-model#1401, lutaml/lutaml-model#1402) stay as
  pending examples (#35).
- GB 2020 and JIS 2019 DocumentStyle labeling instances as conformance
  fixtures (LML + YAML realizations) with byte-exact engine walks —
  GB/T 1.1—2020 9.10.2/9.11.2 per-clause example/note restart among
  them; pure profile data, no engine changes (#34, #37).

## [0.1.7] - 2026-11-30

Tagged and published on rubygems (Trusted Publishing run
2026-11-30); no GitHub Release object exists for it, per the
`release_notes: manual` opt-out.

### Added

- Cross-runtime labeling benchmark: one identical workload across the
  four engines (ruby, rs, py, ts), gated on byte-identical label maps
  and per-engine YAML/LML realization parity.
- The testsuite sync flow under `tools/`: kaleidl-testsuite is the
  consumable snapshot of the suite's vectors and profiles.

### Changed

- README usage examples use the real entry points (`load_profile`,
  `label_context`, `labels_by_element_id`); the old examples predate
  the MN 112 evaluator and referenced the deleted Adapters namespace.
- The default sequence registry is memoized: the fifteen sequences are
  pure position formatters, and rebuilding them per lookup cost ~89% of
  `Engine#label` wall time (130.9 ms to 14.6 ms on the 455-element
  benchmark tree).

## [0.1.6] - 2026-11-29

### Changed

- The gem is renamed `kaleidl` (module `Kaleidl`); the label
  auto-assignment language it implements stays LADL.

## [0.1.5] - 2026-11-29

### Added

- Label catalogs are Fluent messages resolved by fluent-min: catalog
  values carry `{ $n }`, `{ $pn }`, `{ $parent }` and `{ $self }`
  placeables bound from the labeller bindings, and messages may
  reference one another. Language selection is catalog selection, so
  one scheme per flavor renders in every language with zero
  duplication.

### Changed

- The dependency is `rhoella ~> 0.1` resolved from rubygems.org,
  replacing the interim git pin (fluent-min is renamed rhoella).

### Fixed

- Catalog values referencing unknown messages stay a profile error.

## [0.1.4] - 2026-11-28

### Added

- The ISO/IEC fixture labels the Directives Part 2 categories no
  profile bound: notes to figures and tables with per-figure/table
  restart, notes to terminological entries always numbered even when
  single, document-sequential footnotes, numbered bibliography entries,
  and Introduction subclauses numbered 0.1, 0.2. The note-to-entry term
  word is its own vocabulary key, distinct from the text note NOTE.

## [0.1.3] - 2026-11-27

### Added

- Golden-tree parity spec: the MN 112 golden document labels
  identically under the LML and YAML realizations, with spot pins for
  the clause and annex schemes and the unnumbered lone NOTE.

### Changed

- ISO reference form per the ISO rule: "Clause 1" and "Clause A.1" at
  the first level (per-context global templates), bare ("1.1",
  "A.1.1") deeper; assignment labels stay the bare number, and term
  words belong to host reference composition.

## [0.1.2] - 2026-11-27

### Added

- The YAML realization: profiles load from either realization
  (`load_profile` dispatches on the file extension); the YAML form
  validates against the specification's rejection list, and equivalence
  is proven on the specification's own worked pair.
- `{key}` label-vocabulary tokens: template patterns reference label
  words by key, resolved through a per-document labels dictionary with
  the isodoc i18n defaults — one scheme renders in every language.

### Changed

- MN 112 implemented properly: scoping is declared on the content tree
  via `label_context`, and the evaluator is a thin kernel over the
  three model trees; `%pn` and `%parent` follow the association chain.
- ContentElement always carries `children` and `id`; the evaluator
  reads them directly instead of `respond_to?` feature probes.

### Removed

- The metanorma-document adapter: hosts build their own ContentElement
  trees; `load_profile` and `ContentElement` are the entire interface.

## [0.1.1] - 2026-11-26

### Added

- Bundled IALA label profiles for the guideline family (G1199: bare
  dotted hierarchical clause numbers, per-chapter figures "Figure 3-1")
  and the standard family (S1040: trailing-dot clause labels), from
  mn-samples-iala evidence.

### Changed

- Flavor profiles are extracted from the engine gem (the IETF profile
  moves to metanorma-ietf [ietf#355], the IALA profiles to
  metanorma-taste); the engine ships the runtime only, with the
  MN 112-A worked instance as the conformance fixture and
  `load_profile` as the single entry point.
- CI, Rakefile, gemspec metadata (adds `changelog_uri`), .gitignore and
  rubocop target conformed to the lutaml fleet shape; CI no longer
  fails at a `rake rubocop` step the gem never defined.

## [0.1.0] - 2026-11-26

### Added

- Initial implementation of the LADL engine per MN 112: the `.lml`
  profile parser for the MN 112 LutaML instance syntax, lutaml-model
  profile models, the three-tree labeling runtime (content, context
  and labeller trees) with the MN 112 label resolution algorithm, the
  MN 112 default sequences, the ISO/IEC label style profile (the
  MN 112-A worked instance) and a metanorma-document adapter; 160
  specs.
- Bundled IETF profile verified against xml2rfc 3.35.0, for
  metanorma-ietf#355.

### Changed

- ArabicNumericSequence restored to its MN 112 definition
  (Arabic-script numerals), with ArabicIndicNumericSequence kept as the
  RTL spelling; MN 112 ambiguities 1, 4, 7 and 9 resolved by evidence.
- The lutaml-lml `isa` inheritance spelling accepted beside MN 112's
  `Foo < Bar` form.

### Fixed

- ISO/IEC profile gaps fixed by engine evidence: annex subclauses label
  hierarchically (A.1.1), notes and examples restart per section, and
  lone notes render "NOTE".
