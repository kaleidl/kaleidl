# frozen_string_literal: true

require "rhoella"

module Kaleidl
  module Runtime
    # MN 112 "string interpolation" — substitutes variable placeholders
    # in a label template pattern with actual values to construct a
    # rendered label.
    #
    # Supported placeholders:
    #
    # * `%n`      — the labeller value (sequence value at this position)
    # * `%pn`     — the parent labeller value (hierarchical path of the
    #               nearest enclosing parent-labeled element)
    # * `%h`      — the element's hierarchical path (Label.hierarchical)
    # * `%parent` — the rendered global label of the parent context
    #               element
    # * `%self`   — the rendered local label of the element itself
    # * `%target`, `%target_assignment`, `%target_h`, `%target_parent`
    #             — a cross-reference (kaleidl/kaleidl-rs#103) to the
    #               element named by the element's `target`: the
    #               target's reference, assignment, hierarchical path,
    #               and carrier global label. Rendered as an internal
    #               marker the engine substitutes from the completed
    #               label map after the whole tree is labeled.
    # * `{key}`   — a label vocabulary key, resolved through the labels
    #               dictionary supplied with the profile (the host
    #               document's i18n table, e.g. annex: "Annexe" for
    #               French). Profiles carry the labeling SCHEME; the
    #               vocabulary is language data and comes from the host.
    #               Keys absent from the dictionary fall back to the
    #               English default vocabulary; keys absent from both
    #               are profile errors.
    module Renderer
      PLACEHOLDER = /%target_assignment|%target_parent|%target_h|%target|%pn|%parent|%self|%h|%n|\{([A-Za-z][A-Za-z0-9_]*)\}/.freeze

      # The markers a `%target…` placeholder renders — open, form name,
      # id, close — which the engine resolves against the completed
      # label map (kaleidl/kaleidl-rs#103).
      TARGET_MARKER_OPEN = "\u0001"
      TARGET_MARKER_SEP = "\u0002"
      TARGET_MARKER_CLOSE = "\u0003"
      TARGET_TOKENS = {
        "%target_assignment" => "assignment",
        "%target_parent" => "parent",
        "%target_h" => "hierarchical",
        "%target" => "reference",
      }.freeze
      TARGET_FORMS = TARGET_TOKENS.values.freeze

      module_function

      # Renders `pattern` with the given bindings. A `%pn` placeholder in
      # the pattern with no parent value bound is a profile error.
      def render(pattern, bindings)
        pattern.to_s.gsub(PLACEHOLDER) do |placeholder|
          case placeholder
          when "%n"
            text(bindings[:n], placeholder, bindings)
          when "%pn"
            text(bindings[:pn], placeholder, bindings)
          when "%h"
            text(bindings[:h], placeholder, bindings)
          when "%parent"
            text(bindings[:parent], placeholder, bindings)
          when "%self"
            text(bindings[:self], placeholder, bindings)
          when "%target", "%target_assignment", "%target_h", "%target_parent"
            target_marker(placeholder, bindings)
          when /\A\{([A-Za-z][A-Za-z0-9_]*)\}\z/
            label_key(Regexp.last_match(1), bindings)
          end
        end
      end

      # A `%target…` placeholder renders an internal marker carrying the
      # form and the target id; the engine substitutes it from the
      # completed label map once the whole tree is labeled. An element
      # with no target cannot render one.
      def target_marker(placeholder, bindings)
        target = bindings[:target]
        if target.nil?
          raise Kaleidl::ResolutionError,
            "template #{bindings[:pattern].inspect} uses #{placeholder} " \
            "but the element has no target"
        end

        "#{TARGET_MARKER_OPEN}#{TARGET_TOKENS.fetch(placeholder)}" \
          "#{TARGET_MARKER_SEP}#{target}#{TARGET_MARKER_CLOSE}"
      end

      # Whether rendered text carries a `%target…` marker.
      def target_marker?(text)
        text.to_s.include?(TARGET_MARKER_OPEN)
      end

      # The catalog value is a Fluent message pattern (Metanorma's
      # l10n layer is the rhoella engine): term words are plain
      # messages, designations that need engine values carry
      # `{ $n }`, `{ $pn }`, `{ $parent }` and `{ $self }` placeables
      # bound from the labeller bindings.
      def label_key(key, bindings)
        value = catalog_value(key, bindings)
        # A label vocabulary is the host's own contract: the engine
        # renders unknown references softly (per the upstream Fluent
        # fixtures), but a catalog value referencing a message absent
        # from the vocabulary is a profile error, not a "{nowhere}"
        # string leaking into a published document.
        table = message_table(bindings)
        missing = Rhoella::Parser.new(value).references - table.keys
        unless missing.empty?
          raise Rhoella::ResolutionError,
            "references unknown message(s) #{missing.join(', ')}"
        end
        check_catalog_cycles!(key, value, table)

        # The catalog's reserved `_locale` entry selects the CLDR
        # plural-category locale (default "en"); rhoella renders the
        # Fluent pattern — placeables, references, and selectors under
        # the exact-then-CLDR-category-then-default rule.
        Rhoella.format(value, {
          "n" => bindings[:n].to_s,
          "pn" => bindings[:pn].to_s,
          "parent" => bindings[:parent].to_s,
          "self" => bindings[:self].to_s,
        }, table, locale: (bindings[:labels] || {})["_locale"] || "en",
           use_isolating: false)
      rescue Rhoella::Error => e
        raise Kaleidl::ResolutionError,
          "template #{bindings[:pattern].inspect} resolves " \
          "{#{key}} to the message #{value.inspect}, which failed " \
          "to render: #{e.message}"
      end

      # The stack carries the resolving key first, so `> 6` is the same
      # boundary as the Rust core, kaleidl-ts and kaleidl-py — their
      # stacks start empty and guard `>= 5`: five nested catalog
      # references resolve, the sixth raises (kaleidl/kaleidl#108, pinned
      # by spec/runtime/message_catalog_spec.rb).
      def check_catalog_cycles!(key, value, table, stack = [key])
        if stack.length > 6
          raise Rhoella::ResolutionError, "catalog message nesting too deep"
        end
        Rhoella::Parser.new(value).references.each do |ref|
          if stack.include?(ref)
            raise Rhoella::ResolutionError, "cyclic catalog message reference: #{ref}"
          end
          next unless table.key?(ref)

          check_catalog_cycles!(ref, table[ref], table, stack + [ref])
        end
      end

      # The host catalog plus the English default vocabulary form the
      # message catalog that references inside catalog messages resolve
      # against.
      def message_table(bindings)
        table = Defaults::LABEL_VOCABULARY.merge(bindings[:labels] || {})
        table.transform_values(&:to_s)
      end

      def catalog_value(key, bindings)
        labels = bindings[:labels] || {}
        return labels[key].to_s if labels.key?(key)

        Defaults::LABEL_VOCABULARY.fetch(key) do
          raise Kaleidl::ResolutionError,
            "template #{bindings[:pattern].inspect} uses {#{key}} " \
            "but the key is in neither the labels dictionary nor the " \
            "default vocabulary"
        end
      end

      def text(value, placeholder, bindings)
        return value.to_s unless value.nil?
        return "" if placeholder == "%parent" || placeholder == "%self"

        raise Kaleidl::ResolutionError,
          "template #{bindings[:pattern].inspect} uses #{placeholder} " \
          "but the labeller has no parent labeller bound for this element"
      end
    end
  end
end
