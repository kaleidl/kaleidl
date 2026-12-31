# frozen_string_literal: true

require "json"

module Kaleidl
  module Runtime
    # The output of a labeling run: the Kaleidl::Label assigned to each
    # content element, in document order, with lookup by element
    # identity.
    class Result
      include Enumerable

      # The schema tag of the JSON-LD label manifest (kaleidl/kaleidl#134):
      # {#manifest_jsonld} writes it under "schema".
      MANIFEST_JSONLD_SCHEMA = "kaleidl-label-manifest-jsonld/1"

      # The @vocab namespace of the JSON-LD label manifest: the Kaleidl
      # vocabulary the manifest's members project into.
      MANIFEST_JSONLD_VOCAB = "https://www.kaleidl.org/ns#"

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

      # The JSON-LD projection of the label manifest
      # (kaleidl/kaleidl#134, schema `kaleidl-label-manifest-jsonld/1`): the
      # `LabelManifest` envelope carrying one `ElementLabel` per {#manifest}
      # entry, in the manifest's order and under its rules (elements
      # without an id are omitted; a repeated id keeps its first position
      # and takes the last label). Each entry carries the manifest's own
      # members plus `element` (the element id); key order is fixed for
      # byte-for-byte parity. An empty manifest still emits the envelope
      # with an empty `labels` array. `anchor` doubles as a stable
      # fragment identifier for standards-as-data addressing.
      def manifest_jsonld
        {
          "@context" => {
            "@vocab" => MANIFEST_JSONLD_VOCAB,
            "labels" => { "@container" => "@list" },
          },
          "@type" => "LabelManifest",
          "schema" => MANIFEST_JSONLD_SCHEMA,
          "labels" => manifest.map do |id, record|
            manifest_jsonld_entry(id, record)
          end,
        }
      end

      # The JSON-LD label manifest as pretty-printed JSON (2-space indent)
      # with a trailing newline — the CLI's `--format jsonld` output. An
      # empty manifest still emits the envelope with `"labels": []`; empty
      # containers stay on one line on every Ruby version (json 2.x
      # renders them across lines while Ruby 4.x keeps them inline).
      def manifest_jsonld_json
        "#{pretty_json(manifest_jsonld)}\n"
      end

      # Makes this result shareable read-only across Ractors and returns
      # it: the result, its labels and the content elements it references
      # (the run's shareable closure) are deep-frozen in place. A result
      # references the host's content tree, so sharing it shares the
      # tree; call this once the tree is final.
      def make_shareable
        Ractor.make_shareable(self)
      end

      private

      # One JSON-LD ElementLabel record: the element id under `element`
      # and the manifest record's members, in the format's fixed key order.
      def manifest_jsonld_entry(id, record)
        {
          "@type" => "ElementLabel",
          "element" => id,
          "assignment" => record["assignment"],
          "reference" => record["reference"],
          "hierarchical" => record["hierarchical"],
          "sequence_value" => record["sequence_value"],
          "position" => record["position"],
          "labeller_id" => record["labeller_id"],
          "anchor" => record["anchor"],
        }
      end

      # Pretty-printed JSON with empty arrays and objects kept on one line
      # ("[]", "{}"): json 2.x (Ruby 3.1-3.3) renders them across lines
      # while Ruby 4.x keeps them inline.
      def pretty_json(value)
        JSON.pretty_generate(value)
          .gsub(/\[\n\s*\]/, "[]")
          .gsub(/\{\n\s*\}/, "{}")
      end
    end
  end
end
