# Fuzzing the LML parser

`fuzz_lml_parse` fuzzes the pure-Ruby LML parser
(`Kaleidl::Lml::Parser`) with arbitrary bytes (kaleidl/kaleidl#153). It
runs under [ruzzy](https://github.com/trailofbits/ruzzy), a
coverage-guided libFuzzer harness for Ruby, both locally and in CI with
[ClusterFuzzLite](https://google.github.io/clusterfuzzlite/).

## Files

| Path | What it is |
| --- | --- |
| `fuzz/fuzz_lml_parse.rb` | ruzzy tracer: instruments branch coverage and loads the harness |
| `fuzz/fuzz_lml_parse_harness.rb` | the target lambda — `Kaleidl::Lml::Parser.parse(data)`, rescuing only `Kaleidl::ParseError` |
| `.clusterfuzzlite/Dockerfile` | ClusterFuzzLite build image (`base-builder-ruby`, which ships Ruby and ruzzy) |
| `.clusterfuzzlite/build.sh` | stages `lib/`, the tracer/harness pair and ruzzy's gem install into `$OUT` and emits the `fuzz_lml_parse` wrapper |
| `.clusterfuzzlite/project.yaml` | ClusterFuzzLite project metadata (`language: ruby`, libFuzzer, address sanitizer) |
| `.github/workflows/fuzz.yml` | nightly + on-dispatch ClusterFuzzLite run (never on pull requests) |

A parse refusal is not a crash: the harness swallows only
`Kaleidl::ParseError`. Any other exception (or a sanitizer finding) is a
parser bug and fails the run; the crashing input is uploaded as a
workflow artifact.

## Running locally

Install [ruzzy](https://github.com/trailofbits/ruzzy#installing) and,
from the repository root on Linux:

```sh
LD_PRELOAD=$(ruby -e 'require "ruzzy"; print Ruzzy::ASAN_PATH') \
  ruby fuzz/fuzz_lml_parse.rb
```

On macOS use `DYLD_INSERT_LIBRARIES` instead of `LD_PRELOAD`:

```sh
DYLD_INSERT_LIBRARIES=$(ruby -e 'require "ruzzy"; print Ruzzy::ASAN_PATH') \
  ruby fuzz/fuzz_lml_parse.rb
```

Extra arguments are passed to libFuzzer, e.g. `-max_total_time=60`, a
corpus directory, or a crashing input file to reproduce:

```sh
LD_PRELOAD=$(ruby -e 'require "ruzzy"; print Ruzzy::ASAN_PATH') \
  ruby fuzz/fuzz_lml_parse.rb -max_total_time=60
LD_PRELOAD=$(ruby -e 'require "ruzzy"; print Ruzzy::ASAN_PATH') \
  ruby fuzz/fuzz_lml_parse.rb /path/to/crash-<hash>
```

The parser needs only `lib/kaleidl/errors.rb` and `lib/kaleidl/lml*`, so
the harness adds `lib/` to the load path directly instead of loading the
whole gem (no lutaml, precono or rhoella at runtime).

## In CI

`.github/workflows/fuzz.yml` runs every night at 03:17 UTC and on
`workflow_dispatch`. It builds the fuzzer from `.clusterfuzzlite/` with
`google/clusterfuzzlite/actions/build_fuzzers` and runs `fuzz_lml_parse`
for 60 seconds under the address sanitizer with
`google/clusterfuzzlite/actions/run_fuzzers` in `batch` mode. The
workflow holds `contents: read` only and never runs on pull requests, so
a fuzzing run cannot block a PR. A crash fails the nightly run and its
input is attached to the run as an artifact.
