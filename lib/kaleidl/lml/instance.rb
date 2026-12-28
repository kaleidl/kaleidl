# frozen_string_literal: true

module Kaleidl
  module Lml
    # A parsed `instance` declaration from a `.lml` document: its name,
    # its base class (after `<`), and its attribute map. Attribute values
    # are plain Ruby data: String, Integer, true/false, nil, Array, or a
    # nested Hash (from `{ ... }` blocks). `references` lists the value
    # positions that were references (bare identifiers or `ref:(Name)`
    # forms) so the loader can verify they resolve. `override` marks an
    # instance declared with the `override` keyword prefix: it replaces
    # the same-named imported instance at its position
    # (kaleidl/kaleidl-rs#87).
    class Instance
      attr_reader :name, :base, :attributes, :references, :reference_paths,
                  :override

      alias override? override

      def initialize(name:, base: nil, attributes: {}, references: [],
                     reference_paths: [], override: false)
        @name = name
        @base = base
        @attributes = attributes
        @references = references
        @reference_paths = reference_paths
        @override = override
      end
    end
  end
end
