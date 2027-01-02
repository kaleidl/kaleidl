# ClusterFuzzLite build image for the pure-Ruby LML parser fuzz target
# (kaleidl/kaleidl#153).
#
# base-builder-ruby ships Ruby and a ruzzy install (/install/ruzzy), the
# coverage-guided fuzzer for pure Ruby. The LML parser is pure Ruby, so
# no other gem dependencies are installed; .clusterfuzzlite/build.sh
# stages lib/, the ruzzy tracer/harness pair and the ruzzy install into
# $OUT.
# Pinned by digest (kaleidl/kaleidl#159, OpenSSF Scorecard
# Pinned-Dependencies): the ubuntu-24-04 tag currently resolves to this
# digest. Refresh with:
#   docker buildx imagetools inspect \
#     gcr.io/oss-fuzz-base/base-builder-ruby:ubuntu-24-04
# and update both the tag and @sha256: digest below when OSS-Fuzz rebuilds
# the builder image.
# gcr.io/oss-fuzz-base/base-builder-ruby:ubuntu-24-04
# sha256:7244c03d88f62236b13629c9bd8b3962c85ac1a83c3065b3beb8609218f9f9e3
FROM gcr.io/oss-fuzz-base/base-builder-ruby:ubuntu-24-04@sha256:7244c03d88f62236b13629c9bd8b3962c85ac1a83c3065b3beb8609218f9f9e3

COPY . $SRC/kaleidl
COPY ./.clusterfuzzlite/build.sh $SRC/build.sh

WORKDIR $SRC/kaleidl
