# Contributing to kaleidl

This gem is the original pure-Ruby implementation of MN 112 (LADL), and
the home of the `.lml` fixtures the fleet's shared examples derive from.

## Where behavior changes start

The conformance reference is the Rust core,
[kaleidl-rs](https://github.com/kaleidl/kaleidl-rs): a change to labeling
behavior lands there first, with the vectors that pin it, and then flows
out to the runtimes. The pure gem's last RubyGems publish was 0.1.22;
from 0.1.23 the same `kaleidl` gem record carries the native runtime, so
a behavior fix belongs in the core, not here. What belongs here is what
this repository still owns: its parser and loader, and the
`spec/fixtures/*.lml` profiles.

`spec/fixtures/iso_iec_label_style.lml` sources the testsuite's
`mn112a-label-style` profile — change it and the testsuite needs a re-sync.

## Development

```sh
bundle install
bundle exec rspec                               # full suite
bundle exec rspec spec/runtime/runtime_spec.rb   # one file
bundle exec rspec -e "some example text"        # one example
bundle exec rubocop                             # lint (.rubocop.yml)
```

## Shared examples and the sync flow

Profiles and worked documents live in
[kaleidl-testsuite](https://github.com/kaleidl/kaleidl-testsuite),
published as `v`-prefixed tags; every runtime vendors that snapshot. The
flow runs one way — this repository's fixtures and the core's bins
generate the expected maps, the testsuite publishes the snapshot, the
runtimes vendor it:

```sh
bundle exec sh tools/sync_testsuite.sh <testsuite-checkout>
```

The script copies the fixture into the checkout, verifies every LML/YAML
pair derives identical instance data, and regenerates the maps. A clean
run leaves no diff; any diff is the next snapshot. The testsuite's Ruby
`tools/*.rb` are the legacy flow, kept for cross-checks. Details in the
[testsuite README](https://github.com/kaleidl/kaleidl-testsuite#sync).

## Releases

The fleet shares one release line. The bare `kaleidl` RubyGems record is
released by [kaleidl-ruby](https://github.com/kaleidl/kaleidl-ruby) (the
native gem) from 0.1.23 onward; this repository's version number is kept
in step with the fleet in git only — `lib/kaleidl/version.rb` and the
changelog are bumped in a PR, and the cimas `release` workflow is not
dispatched from here. Never pick a version number unasked.

Merging a `release/*` pull request runs the cimas `rubygems-release`
workflow leg, which creates the annotated `vX.Y.Z` tag as
`github-actions[bot]` — `skip_push: true` means no gem is pushed to
RubyGems, the pure line is released by tag only (observed for `v0.1.25`).

## Docs

The guide and the playground live on
[www.kaleidl.org](https://www.kaleidl.org). `README.adoc` here is the
engine reference, and its numbered list of MN 112 ambiguities is binding:
check it before reopening a spec reading.

## Pull requests

- Every change arrives as a pull request; nothing lands on `main` by
  direct commit.
- CI must be green before merge.
- Keep a pull request to one concern.
- Commits carry their human author only — no tool attribution trailers.

## Code of Conduct

Participation in this project is governed by the [Code of Conduct](CODE_OF_CONDUCT.md).
Report unacceptable behavior to open.source@ribose.com.

## Issues and discussions

Use the issue templates for bug reports, feature requests and
conformance-vector proposals. Questions and ideas are welcome in
[Discussions](https://github.com/kaleidl/kaleidl/discussions).
