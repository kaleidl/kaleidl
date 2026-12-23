# frozen_string_literal: true

module Kaleidl
  module Sequences
    # The default labeling sequences a LADL-compliant runtime must
    # provide (MN 112 "NumericSequence"): loaded from the shared
    # builtins.json definitions (the mn112-builtins/1 SSOT).
    module Registry
      module_function

      # The default sequences — global read-only content: built once and
      # made shareable in the main Ractor, so every worker reads the same
      # frozen table (publish_ractor_state! warms it at require).
      def defaults
        @defaults ||= Ractor.make_shareable(
          Kaleidl::Builtins.sequences.each_with_object({}) do |(name, spec), out|
            klass = Kaleidl.const_get(spec["type"], false)
            out[name] = klass.new(**spec["properties"].transform_keys(&:to_sym))
          end,
        )
      end

      # Looks up a sequence by instance name in the default registry.
      def lookup(name)
        defaults[name]
      end
    end
  end
end
