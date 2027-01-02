# frozen_string_literal: true

# ruzzy tracer for the pure-Ruby LML parser fuzz target
# (kaleidl/kaleidl#153). Ruzzy instruments branch coverage for the Ruby
# code loaded by the harness and requires it; the harness
# (fuzz_lml_parse_harness.rb) offers arbitrary bytes to
# Kaleidl::Lml::Parser.
#
# Run locally from the repository root (with ruzzy installed):
#
#   LD_PRELOAD=$(ruby -e 'require "ruzzy"; print Ruzzy::ASAN_PATH') \
#     ruby fuzz/fuzz_lml_parse.rb
#
# In CI, ClusterFuzzLite runs this file through the $OUT/fuzz_lml_parse
# wrapper built by .clusterfuzzlite/build.sh.

require "ruzzy"

Ruzzy.trace(File.expand_path("fuzz_lml_parse_harness.rb", __dir__))
