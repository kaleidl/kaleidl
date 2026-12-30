# frozen_string_literal: true

module Kaleidl
  # Profile lint (kaleidl/kaleidl-rs#101): the findings a reviewer wants
  # before a profile ships, computed from the profile alone — no document
  # needed. Mirrors the core's `lint.rs`: instances no path from the style
  # reaches, contexts no labeller labels in, labellers without a template
  # (an error), duplicate labeller ids, and profile sequences that shadow
  # a built-in — the same codes, severities, messages and ordering.
  module Lint
    # The properties whose values name other instances (as `{"ref": Name}`
    # mappings or plain strings) — the references reachability walks. A
    # style's `labellers` list may name a labeller by its `id` property
    # instead (`id:clause_labeller`), the form the runtime resolver accepts
    # too.
    REFERENCE_KEYS = %w[
      labellers contexts templates sequences elements labels parent context
      sequence template global_template label
    ].freeze

    module_function

    # Lints a loaded profile: the findings ordered most severe first, then
    # by the instance they name and the check code. Each finding is a Hash
    # with `code`, `severity` (`error` or `warning`), `instance` (the
    # instance name, or nil) and `message`.
    def findings(profile)
      instances = profile.instances
      result = []

      reached = reached_indices(instances)
      result.concat(unreachable_findings(instances, reached)) if reached
      result.concat(check_findings(instances))
      result.concat(duplicate_labeller_id_findings(instances))

      result.sort_by { |finding| sort_key(finding) }
    end

    # The indices of the instances reachable from the LabelStyle through
    # references. nil when the profile declares no style — nothing is
    # reachable then, and nothing is reported as dead either.
    def reached_indices(instances)
      reached = Array.new(instances.length, false)
      queue = instances.each_index.select { |index| instances[index].base == "LabelStyle" }
      return nil if queue.empty?

      until queue.empty?
        index = queue.pop
        next if reached[index]

        reached[index] = true
        references(instances[index]).each do |reference|
          target = resolve_reference(instances, reference)
          queue.push(target) unless target.nil?
        end
      end
      reached
    end

    # The index of the instance a reference names: `id:<identifier>` finds
    # the first Labeller whose `id` property is the identifier, falling
    # back to the instance name; anything else is the first instance of
    # that name.
    def resolve_reference(instances, reference)
      if reference.start_with?("id:")
        identifier = reference.delete_prefix("id:")
        found = instances.index do |instance|
          instance.base == "Labeller" &&
            property_string(instance.attributes, "id") == identifier
        end
        return found unless found.nil?
      end
      instances.index { |instance| instance.name == reference }
    end

    # Every reference an instance carries: the `{"ref": Name}` objects
    # anywhere in its attributes, plus the plain strings under the
    # reference keys.
    def references(instance)
      out = []
      collect_refs(instance.attributes, out)
      REFERENCE_KEYS.each do |key|
        next unless instance.attributes.key?(key)

        value = instance.attributes[key]
        items = value.is_a?(Array) ? value : [value]
        items.each { |item| out << item if item.is_a?(String) }
      end
      out
    end

    # Every `{"ref": "Name"}` in an attribute tree, at any depth.
    def collect_refs(value, out)
      case value
      when Hash
        if value.length == 1 && value["ref"].is_a?(String)
          out << value["ref"]
        else
          value.each_value { |nested| collect_refs(nested, out) }
        end
      when Array
        value.each { |item| collect_refs(item, out) }
      end
    end

    def unreachable_findings(instances, reached)
      findings = []
      instances.each_with_index do |instance, index|
        next if reached[index]

        findings << finding(
          "unreachable_instance",
          "warning",
          instance.name,
          "#{instance.base} #{instance.name.inspect} is not reachable from the style — " \
          "no context, labeller or template references it",
        )
      end
      findings
    end

    def check_findings(instances)
      labeled_contexts = instances
                         .select { |instance| instance.base == "Labeller" }
                         .map { |labeller| ref_value(labeller.attributes, "context") }
      findings = []
      instances.each do |instance|
        case instance.base
        when "LabelContext"
          unless labeled_contexts.any? { |context| context == instance.name }
            findings << finding(
              "context_without_labeller",
              "warning",
              instance.name,
              "label context #{instance.name.inspect} has no labeller bound to it — " \
              "an element declaring it takes the nearest ancestor's label",
            )
          end
        when "Labeller"
          if ref_values(instance.attributes, "template").empty?
            findings << finding(
              "labeller_without_template",
              "error",
              instance.name,
              "labeller #{instance.name.inspect} has no label template — " \
              "labeling an element it labels fails",
            )
          end
        when "NumericSequence", "CharacterSequence"
          next unless Builtins.sequences.key?(instance.name)

          findings << finding(
            "sequence_shadows_builtin",
            "warning",
            instance.name,
            "sequence #{instance.name.inspect} shadows the built-in sequence of the same name",
          )
        end
      end
      findings
    end

    def duplicate_labeller_id_findings(instances)
      findings = []
      seen = {}
      instances.each do |instance|
        next unless instance.base == "Labeller"

        id = property_string(instance.attributes, "id")
        next if id.nil?

        if seen.key?(id)
          findings << finding(
            "duplicate_labeller_id",
            "warning",
            instance.name,
            "labeller id #{id.inspect} is also declared by #{seen[id].inspect} — " \
            "a label's labeller_id does not say which labeller assigned it",
          )
        else
          seen[id] = instance.name
        end
      end
      findings
    end

    def finding(code, severity, instance, message)
      {
        "code" => code,
        "severity" => severity,
        "instance" => instance,
        "message" => message,
      }
    end

    # Severity rank (errors first), then instance (nil sorts first), then
    # the check code — the core's lint ordering.
    def sort_key(finding)
      [
        finding["severity"] == "error" ? 0 : 1,
        finding["instance"].nil? ? 0 : 1,
        finding["instance"].to_s,
        finding["code"],
      ]
    end

    # The value of a single-reference attribute: the referenced instance
    # name for a `{"ref": Name}` mapping or plain string, "" when the
    # attribute is absent or not a reference.
    def ref_value(attributes, key)
      case attributes[key]
      when Hash then attributes[key]["ref"].is_a?(String) ? attributes[key]["ref"] : ""
      when String then attributes[key]
      else ""
      end
    end

    # The referenced instance names of a (possibly single-valued)
    # reference-list attribute; absent when the attribute is missing or an
    # empty list.
    def ref_values(attributes, key)
      return [] unless attributes.key?(key)

      value = attributes[key]
      items = value.is_a?(Array) ? value : [value]
      items.map do |item|
        case item
        when Hash then item["ref"].is_a?(String) ? item["ref"] : ""
        when String then item
        else ""
        end
      end
    end

    def property_string(attributes, key)
      value = attributes[key]
      value if value.is_a?(String)
    end
  end
end
