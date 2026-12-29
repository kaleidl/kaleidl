# frozen_string_literal: true

module Kaleidl
  # Base error class for all LADL failures.
  class Error < StandardError
    # The failure as a Precono::Diagnostic record (kaleidl/kaleidl#114):
    # code KALEIDL_PARSE_ERROR / KALEIDL_RESOLUTION_ERROR /
    # KALEIDL_SEQUENCE_EXHAUSTED for the subclasses, KALEIDL_ERROR for the
    # base — severity "error", source "kaleidl".
    def diagnostic
      Kaleidl.diagnostic_for(self)
    end
  end

  # Raised when a `.lml` profile document cannot be parsed.
  class ParseError < Error; end

  # Raised when a profile references an instance that does not exist.
  class ResolutionError < Error; end

  # Raised when a sequence is asked for a position it cannot produce
  # (e.g. a CharacterSequence with expansion rule "none" past its end).
  class SequenceExhaustedError < Error; end
end
