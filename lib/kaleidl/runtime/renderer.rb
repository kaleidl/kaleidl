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
    # * `%parent` — the rendered global label of the parent context
    #               element
    # * `%self`   — the rendered local label of the element itself
    # * `{key}`   — a label vocabulary key, resolved through the labels
    #               dictionary supplied with the profile (the host
    #               document's i18n table, e.g. annex: "Annexe" for
    #               French). Profiles carry the labeling SCHEME; the
    #               vocabulary is language data and comes from the host.
    #               Keys absent from the dictionary fall back to the
    #               English default vocabulary; keys absent from both
    #               are profile errors.
    module Renderer
      PLACEHOLDER = /%pn|%parent|%self|%n|\{([A-Za-z][A-Za-z0-9_]*)\}/.freeze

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
          when "%parent"
            text(bindings[:parent], placeholder, bindings)
          when "%self"
            text(bindings[:self], placeholder, bindings)
          when /\A\{([A-Za-z][A-Za-z0-9_]*)\}\z/
            label_key(Regexp.last_match(1), bindings)
          end
        end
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
        prepared = resolve_plural_selectors(value, bindings)

        Rhoella.format(prepared, {
          "n" => bindings[:n].to_s,
          "pn" => bindings[:pn].to_s,
          "parent" => bindings[:parent].to_s,
          "self" => bindings[:self].to_s,
        }, table)
      rescue Rhoella::Error => e
        raise Kaleidl::ResolutionError,
          "template #{bindings[:pattern].inspect} resolves " \
          "{#{key}} to the message #{value.inspect}, which failed " \
          "to render: #{e.message}"
      end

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

      FLUENT_MAX_DEPTH = 5
      SELECTOR_VARS = %w[n pn parent self].freeze

      # Substitutes every Fluent selector placeable in the pattern with
      # its chosen variant's text: exact string match first, then the
      # CLDR cardinal category of an integer value for the catalog's
      # `_locale` (default "en"), then the `*` variant. The remaining
      # placeables ($vars, message references) are left for rhoella.
      def resolve_plural_selectors(pattern, bindings, depth = 0)
        if depth > FLUENT_MAX_DEPTH
          raise Rhoella::ResolutionError, "catalog message nesting too deep"
        end
        out = +""
        i = 0
        while i < pattern.length
          ch = pattern[i]
          if ch == "\\" && i + 1 < pattern.length && "{}\\".include?(pattern[i + 1])
            out << pattern[i + 1]
            i += 2
            next
          end
          if ch == "{"
            close = find_matching_brace(pattern, i)
            if close.nil?
              out << ch
              i += 1
              next
            end
            inner = pattern[(i + 1)...close].strip
            if inner.include?("->")
              out << resolve_plural_selector(inner, bindings, depth)
            else
              out << pattern[i..close]
            end
            i = close + 1
            next
          end
          out << ch
          i += 1
        end
        out
      end

      def find_matching_brace(pattern, open_index)
        depth = 0
        i = open_index
        while i < pattern.length
          if pattern[i] == "\\" && i + 1 < pattern.length && "{}\\".include?(pattern[i + 1])
            i += 2
            next
          end
          depth += 1 if pattern[i] == "{"
          if pattern[i] == "}"
            depth -= 1
            return i if depth.zero?
          end
          i += 1
        end
        nil
      end

      def resolve_plural_selector(inner, bindings, depth)
        lhs, rhs = inner.split("->", 2)
        name = lhs.strip.delete_prefix("$").strip
        value = SELECTOR_VARS.include?(name) ? bindings[name.to_sym].to_s : ""
        locale = (bindings[:labels] || {})["_locale"] || "en"
        category = Kaleidl::Plural.category(locale, value)
        variants = selector_variants(rhs)
        chosen = variants.find { |(_, key, _)| key == value } ||
                 (category && variants.find { |(_, key, _)| key == category }) ||
                 variants.find { |(is_default, _, _)| is_default }
        unless chosen
          raise Rhoella::ResolutionError,
            "Fluent selector has no matching or default variant"
        end
        resolve_plural_selectors(chosen[2], bindings, depth + 1)
      end

      # [(is_default, key, pattern), ...] in written order.
      def selector_variants(source)
        variants = []
        i = 0
        while i < source.length
          i += 1 while i < source.length && source[i].match?(/\s/)
          break if i >= source.length
          is_default = source[i] == "*"
          i += 1 if is_default
          unless source[i] == "["
            raise Rhoella::ResolutionError,
              "expected '[' in Fluent selector variant"
          end
          close_bracket = source.index("]", i)
          raise Rhoella::ResolutionError, "unclosed '[' in Fluent selector" if close_bracket.nil?
          key = source[(i + 1)...close_bracket].strip
          value_start = close_bracket + 1
          j = value_start
          brace_depth = 0
          while j < source.length
            if source[j] == "\\" && j + 1 < source.length
              j += 2
              next
            end
            brace_depth += 1 if source[j] == "{"
            if source[j] == "}"
              brace_depth -= 1 if brace_depth.positive?
            elsif brace_depth.zero? &&
                  (source[j] == "[" || (source[j] == "*" && source[j + 1] == "["))
              break
            end
            j += 1
          end
          variants << [is_default, key, source[value_start...j].strip]
          i = j
        end
        variants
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
