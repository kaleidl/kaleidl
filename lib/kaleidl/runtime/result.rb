# frozen_string_literal: true

require "json"

module Kaleidl
  module Runtime
    # The output of a labeling run: the Kaleidl::Label assigned to each
    # content element, in document order, with lookup by element
    # identity.
    class Result
      include Enumerable

      def initialize
        @labels = []
        @by_element = {}.compare_by_identity
      end

      def add(label)
        @labels << label
        @by_element[label.element] = label if label.element
        label
      end

      def each(&block)
        @labels.each(&block)
      end

      def size
        @labels.size
      end
      alias length size

      def empty?
        @labels.empty?
      end

      # The label for the given content element, or nil.
      def label_for(element)
        @by_element[element]
      end

      # The rendered local label for the given content element, or nil.
      def local_for(element)
        label = @by_element[element]
        label&.value
      end

      # The rendered global label for the given content element, or nil.
      def global_for(element)
        label = @by_element[element]
        label&.global_value
      end

      # Labels keyed by the content element id (elements without a
      # non-empty id are omitted).
      def labels_by_element_id
        @labels.each_with_object({}) do |label, hash|
          next unless label.element
          next if label.element.id.nil? || label.element.id.empty?

          hash[label.element.id] = label
        end
      end

      # Anchors keyed by the content element id, in document order
      # (kaleidl/kaleidl-rs#136): elements without a non-empty id or
      # without an anchor are omitted; a repeated id keeps its first
      # position and takes the last anchor.
      def anchors_by_element_id
        @labels.each_with_object({}) do |label, hash|
          next unless label.element
          next if label.element.id.nil? || label.element.id.empty?
          next if label.anchor.nil? || label.anchor.empty?

          hash[label.element.id] = label.anchor
        end
      end

      # The label manifest (kaleidl/kaleidl-rs#85): every labeled
      # element's full {Label#manifest} record keyed by element id, in
      # document order — the provenance behind each label, not only its
      # two rendered forms. Elements without a non-empty id are omitted;
      # a repeated id keeps its first position and takes the last label.
      def manifest
        @labels.each_with_object({}) do |label, out|
          next unless label.element

          id = label.element.id
          next if id.nil? || id.empty?

          out[id] = label.manifest
        end
      end

      # The label manifest as pretty-printed JSON with a trailing newline
      # (the core's `manifest_json`). An empty manifest is always "{}"
      # followed by a newline: JSON.pretty_generate({}) is "{\n}" on
      # Ruby 3.1–3.3 and "{}" on Ruby 4.x.
      def manifest_json
        manifest.empty? ? "{}\n" : "#{JSON.pretty_generate(manifest)}\n"
      end

      # Makes this result shareable read-only across Ractors and returns
      # it: the result, its labels and the content elements it references
      # (the run's shareable closure) are deep-frozen in place. A result
      # references the host's content tree, so sharing it shares the
      # tree; call this once the tree is final.
      def make_shareable
        Ractor.make_shareable(self)
      end
    end
  end
end
