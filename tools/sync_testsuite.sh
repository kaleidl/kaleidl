#!/bin/sh
# Sync the canonical fixtures of this monorepo (the generating
# reference) into a checkout of kaleidl/kaleidl-testsuite (the
# consumable snapshot), then re-verify the snapshot against the
# reference:
#
#   1. spec/fixtures/iso_iec_label_style.lml is the SSOT fixture — it
#      is copied verbatim to vectors/profiles/mn112a-label-style.lml.
#   2. The realization-equivalence guarantee runs over every LML/YAML
#      profile pair (tools/check_realization.rb from the testsuite).
#   3. The expected labels maps are regenerated from the reference
#      (tools/gen_vectors.rb from this monorepo).
#
# The regeneration rewrites the expected maps in place: any diff left
# in the checkout afterwards is a real content change between this
# reference and the published snapshot. Review the diff, commit it in
# the testsuite repo, and publish it as a new tagged snapshot. This
# monorepo keeps its own working fixtures; nothing here deletes or
# rewrites them.
#
# Usage: bundle exec sh tools/sync_testsuite.sh [<testsuite-checkout>]

set -e

checkout="${1:-$(dirname "$0")/../kaleidl-testsuite}"
checkout=$(cd "$checkout" && pwd)
vectors="$checkout/vectors"

if [ ! -d "$vectors/profiles" ]; then
  echo "error: $checkout does not look like a kaleidl-testsuite checkout" >&2
  exit 1
fi

echo "== sync the SSOT fixture (spec/fixtures/iso_iec_label_style.lml)"
cp spec/fixtures/iso_iec_label_style.lml "$vectors/profiles/mn112a-label-style.lml"

echo "== realization equivalence over all profile pairs"
for f in "$vectors"/profiles/*.lml; do
  base="${f%.lml}"
  echo "   $(basename "$base")"
  bundle exec ruby "$checkout/tools/check_realization.rb" "$f" "$base.yaml"
done

echo "== regenerate the expected labels maps from the reference"
bundle exec ruby "$(dirname "$0")/gen_vectors.rb" "$checkout"

echo "== done — remaining diffs in $checkout are the snapshot delta"
echo "   review them, commit in kaleidl/kaleidl-testsuite, tag the next version"
