# frozen_string_literal: true

# Harness for the pure-Ruby LML parser fuzz target (kaleidl/kaleidl#153),
# loaded by the ruzzy tracer fuzz/fuzz_lml_parse.rb (which instruments
# branch coverage for the parser files required below).
#
# Arbitrary bytes are parsed as an LML document. A malformed document is
# the normal case and raises Kaleidl::ParseError; that is the only
# exception rescued here, so any other exception is reported as a crash.

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "kaleidl/errors"
require "kaleidl/lml"
require "ruzzy"

test_one_input = lambda do |data|
  begin
    document = Kaleidl::Lml::Parser.parse(data)
    # Touch the parsed result so every input that parses is walked.
    document.instances.each do |instance|
      instance.name
      instance.base
      instance.attributes
      instance.references
    end
  rescue Kaleidl::ParseError
    # Malformed input is expected fuzz input, not a crash.
  end
  0
end

Ruzzy.fuzz(test_one_input)
