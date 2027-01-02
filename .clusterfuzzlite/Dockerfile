# ClusterFuzzLite build image for the pure-Ruby LML parser fuzz target
# (kaleidl/kaleidl#153).
#
# base-builder-ruby ships Ruby and a ruzzy install (/install/ruzzy), the
# coverage-guided fuzzer for pure Ruby. The LML parser is pure Ruby, so
# no other gem dependencies are installed; .clusterfuzzlite/build.sh
# stages lib/, the ruzzy tracer/harness pair and the ruzzy install into
# $OUT.
FROM gcr.io/oss-fuzz-base/base-builder-ruby:ubuntu-24-04

COPY . $SRC/kaleidl
COPY ./.clusterfuzzlite/build.sh $SRC/build.sh

WORKDIR $SRC/kaleidl
