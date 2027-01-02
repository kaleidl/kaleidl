#!/bin/bash -eu
# ClusterFuzzLite build script for the pure-Ruby LML parser fuzz target
# (kaleidl/kaleidl#153).
#
# The parser is pure Ruby, so there is nothing to compile: stage the
# lib/ tree, the ruzzy tracer/harness pair and ruzzy's gem install
# (from /install/ruzzy in base-builder-ruby) into $OUT. The runner image
# has Ruby but not ruzzy, so the $OUT/fuzz_lml_parse wrapper points
# GEM_HOME/GEM_PATH at the staged copy beside the target and preloads
# ruzzy's sanitizer+libFuzzer library.

mkdir -p "$OUT/fuzz" "$OUT/lib" "$OUT/kaleidl-gem"
cp "$SRC/kaleidl/fuzz/fuzz_lml_parse.rb" \
   "$SRC/kaleidl/fuzz/fuzz_lml_parse_harness.rb" "$OUT/fuzz/"
cp -R "$SRC/kaleidl/lib/." "$OUT/lib/"
rsync -a /install/ruzzy/ "$OUT/kaleidl-gem/"

cat > "$OUT/fuzz_lml_parse" <<'EOF'
#!/usr/bin/env bash
# LLVMFuzzerTestOneInput for fuzzer detection.
this_dir="$(cd "$(dirname "$0")" && pwd)"
export GEM_HOME="$this_dir/kaleidl-gem"
export GEM_PATH="$this_dir/kaleidl-gem"
export RUZZY_ARGV0="$this_dir/fuzz_lml_parse"
ASAN_OPTIONS="allocator_may_return_null=1:detect_leaks=0:use_sigaltstack=0" \
LD_PRELOAD="$(ruby -e 'require "ruzzy"; print Ruzzy::ASAN_PATH')" \
exec ruby "$this_dir/fuzz/fuzz_lml_parse.rb" "$@"
EOF
chmod +x "$OUT/fuzz_lml_parse"
