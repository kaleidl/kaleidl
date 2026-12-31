# frozen_string_literal: true

module Kaleidl
  module Runtime
    # The LADL labeling evaluator (MN 112 "Algorithm to resolve the
    # label for a content element").
    #
    # The evaluator is a thin kernel over the three model trees:
    #
    # * The CONTENT TREE arrives from the host: ContentElements carrying
    #   `type`, and — for elements with children to be labeled — the
    #   DECLARED `label_context` association. The scoping structure is
    #   the host's declaration; the evaluator never infers it.
    # * The CONTEXT TREE and LABELLER TREE come from the profile.
    #
    # Resolution, per MN 112:
    #
    # 1. From the ContentElement, find its applicable LabelContext: the
    #    element's own association, else the closest one navigated
    #    through `parent`.
    # 2. From that context, find the Labeller applicable to the
    #    element's type.
    # 3. The Labeller generates the label: the first LabelTemplate whose
    #    condition holds (the element count of similar elements in the
    #    same context), the Sequence value at the element's position in
    #    that context, and the parent labeller's value where the
    #    template requires it.
    #
    # Counters are scoped by the context instance — the element carrying
    # the association — so like-labeled elements under different
    # carriers number independently.
    class Engine
      # A labeled element planned during the walk.
      Entry = Struct.new(:element, :type, :labeller, :labeller_name,
        :context_name, :carrier_object_id, :carrier_entry, :position,
        :raw_value, :parent_hier, :parent_entry, :hierarchical, :local,
        :global, :anchor, keyword_init: true)

      attr_reader :result, :resolved

      # @param resolved [Runtime::Resolver, Kaleidl::Profile] a resolved
      #   label style, or a profile to resolve
      # @param labels [Hash{String => String}] the label vocabulary for
      #   `{key}` tokens in template patterns — the host document's i18n
      #   table (e.g. annex: "Annexe"); keys absent from the dictionary
      #   fall back to the English default vocabulary
      def initialize(resolved, labels: {})
        @labels = labels || {}
        @resolved = case resolved
        when Runtime::Resolver
          resolved
        when Kaleidl::Profile
          Runtime::Resolver.new(resolved)
        else
          raise Kaleidl::Error,
            "engine requires a Kaleidl::Profile or Runtime::Resolver, " \
            "got #{resolved.class}"
        end
        @plan = []
        @totals = Hash.new(0)
        @counts = Hash.new(0)
        @result = Result.new
        @tree = nil
        @labeled = false
      end

      # Labels the content tree rooted at `root` and returns the
      # Kaleidl::Runtime::Result (frozen: the run's output is read-only;
      # {Result#make_shareable} makes it shareable across Ractors). The
      # labeled tree stays with the engine, so {#relabel} can edit the
      # labeling afterwards.
      def label(root)
        reset_run
        walk(root, [])
        render
        @tree = root
        @labeled = true
        @result.freeze
      end
      alias label_document label

      # The label manifest of the last {#label} (or {#relabel}) run
      # ({Result#manifest}): every labeled element's full record keyed
      # by element id, in document order.
      def manifest
        @result.manifest
      end

      # The label manifest as pretty-printed JSON with a trailing newline
      # ({Result#manifest_json}).
      def manifest_json
        @result.manifest_json
      end

      # The JSON-LD label manifest of the last {#label} (or {#relabel})
      # run ({Result#manifest_jsonld}).
      def manifest_jsonld
        @result.manifest_jsonld
      end

      # The JSON-LD label manifest as pretty-printed JSON with a trailing
      # newline ({Result#manifest_jsonld_json}).
      def manifest_jsonld_json
        @result.manifest_jsonld_json
      end

      # Element id → Label for the last {#label} (or {#relabel}) run
      # ({Result#labels_by_element_id}).
      def labels_by_element_id
        @result.labels_by_element_id
      end
      alias labels labels_by_element_id

      # Element id → anchor for the last {#label} (or {#relabel}) run
      # ({Result#anchors_by_element_id}).
      def anchors_by_element_id
        @result.anchors_by_element_id
      end

      # Re-labels one replaced subtree from the last {#label} (or
      # {#relabel}) — the core's incremental relabel
      # (kaleidl/kaleidl-rs#91). `path` is the child-index path of the
      # replaced element from the tree root (`[1, 0]` is the first child
      # of the root's second child) and `subtree` its new content, a
      # {ContentElement}. The labeling is recomputed over the edited tree
      # (the naive recompute path), so the result is the same as a full
      # {#label} of the edited tree, anchors included; the engine edits
      # its own tree snapshot, never the caller's tree. Returns self.
      def relabel(path, subtree)
        unless @labeled
          raise Kaleidl::Error, "relabel requires a completed label()"
        end
        unless subtree.is_a?(Kaleidl::ContentElement)
          raise Kaleidl::Error,
            "relabel subtree must be a ContentElement, got #{subtree.class}"
        end

        indices = relabel_path(path)
        edited = splice_tree(@tree, indices, subtree)
        reset_run
        walk(edited, [])
        render
        @tree = edited
        @labeled = true
        @result.freeze
        self
      end

      # Error-tolerant labeling (kaleidl/kaleidl-rs#136): the same plan
      # as {#label}, but each element renders independently — an element
      # that fails while rendering or resolving its `%target…` markers
      # is recorded as a LabelError and omitted from the result, while
      # every other element keeps its planned label. A planning (walk)
      # failure returns an empty Result and the single planning error.
      # Errors are in document/plan order; with no errors the result is
      # identical to {#label}.
      def label_report(root)
        reset_run
        begin
          walk(root, [])
        rescue Kaleidl::Error => e
          return LabelReport.new(
            result: Result.new.freeze,
            errors: [label_error(nil, e)],
          )
        end

        failed = {}
        errors = {}
        @plan.each_with_index do |entry, index|
          render_entry(entry)
        rescue Kaleidl::Error => e
          failed[index] = true
          errors[index] = label_error(entry, e)
          clear_entry(entry)
        end

        resolve_targets_recovering(failed, errors)
        build_results(failed)
        ordered = errors.keys.sort.map { |index| errors[index] }
        LabelReport.new(result: @result.freeze, errors: ordered)
      end

      private

      def reset_run
        @result = Result.new
        @plan = []
        @totals = Hash.new(0)
        @counts = Hash.new(0)
        @tree = nil
        @labeled = false
      end

      # Validates and normalizes a relabel path: an Array of non-negative
      # Integers (child indices from the tree root).
      def relabel_path(path)
        unless path.is_a?(Array) && path.all? { |index| index.is_a?(Integer) }
          raise Kaleidl::Error, "relabel path must be an Array of child indices"
        end
        if path.any?(&:negative?)
          raise Kaleidl::Error, "relabel path indices must not be negative"
        end

        path
      end

      # The edited tree for a relabel: clones the nodes along `path` (so
      # the caller's tree is not mutated) and replaces the element at
      # `path` with `subtree`. An empty path replaces the root.
      def splice_tree(node, path, subtree)
        return subtree if path.empty?

        index = path.first
        children = Array(node.children)
        unless index < children.size
          raise Kaleidl::Error,
            "relabel path #{path.inspect} is not in the labeled tree"
        end

        edited_children = children.dup
        edited_children[index] = splice_tree(children[index], path[1..],
                                             subtree)
        clone_element(node, edited_children)
      end

      # A copy of +element+ carrying +children+; the other attributes are
      # carried over verbatim.
      def clone_element(element, children)
        Kaleidl::ContentElement.new(
          id: element.id, type: element.type,
          label_context: element.label_context,
          definition: element.definition, number: element.number,
          target: element.target, children: children,
        )
      end

      # MN 112 step 1 has two independent resolutions:
      #
      # * The element's own LABEL: the first context in the association
      #   chain (self, then ancestors nearest-first) whose labeller
      #   binds the element's type. An association whose context has no
      #   labeller for the type is skipped — it scopes but does not
      #   label (a sub-clause context scopes its notes yet carries no
      #   sub-clause labeller).
      # * The element's SCOPE CARRIER for its descendants and its
      #   `%parent` value: the nearest association (self, then
      #   ancestors), whose context may bind nothing itself.
      def walk(element, ancestors)
        labeller, label_context_name, label_carrier =
          resolve_own_label(element, ancestors)
        association = nearest_association(element, ancestors)
        # The frame carries only the element's OWN declared association
        # — inherited scopes do not masquerade as associations, so the
        # carrier of `%parent` stays the element that declared it.
        frame = { element: element, declared: element.label_context,
          entry: nil }
        frame[:entry] = if labeller
          plan_element(element, labeller, label_context_name,
            label_carrier, association, ancestors)
        end
        ancestors.push(frame)
        children_of(element).each { |child| walk(child, ancestors) }
        ancestors.pop
      end

      # The element's own label: the first context in the association
      # chain (self, then ancestors nearest-first) whose labeller binds
      # the element's type. Associations whose context binds no labeller
      # for the type are skipped — they scope descendants but do not
      # label this element (a sub-clause context scopes its notes yet
      # carries no sub-clause labeller).
      # Returns [labeller, context name, the frame whose context
      # supplied the label].
      def resolve_own_label(element, ancestors)
        if element.label_context
          labeller = resolve_labeller(element.label_context, element.type.to_s)
          return [labeller, element.label_context,
            { element: element, context_name: element.label_context,
              entry: nil }] if labeller
        end
        ancestors.reverse_each do |frame|
          next unless frame[:declared]

          labeller = resolve_labeller(frame[:declared], element.type.to_s)
          return [labeller, frame[:declared], frame] if labeller
        end
        [nil, nil, nil]
      end

      # The nearest association frame (self, then ancestors nearest
      # first).
      def nearest_association(element, ancestors)
        if element.label_context
          return { element: element, context_name: element.label_context,
            entry: nil }
        end

        ancestors.reverse_each do |frame|
          return frame if frame[:declared]
        end
        nil
      end

      # MN 112 step 2: the Labeller applicable to the element's type in
      # the resolved context.
      def resolve_labeller(context_name, type)
        @resolved.labeller_for_context(context_name, type)
      end

      def children_of(element)
        Array(element.children)
      end

      def plan_element(element, labeller, context_name, label_carrier,
        scope_association, ancestors)
        parent = find_parent_entry(labeller, ancestors)
        parent_hier = parent&.hierarchical
        # MN 112 Labeller#hierarchical_separator: the separator written
        # after the parent entry's labeller value in the hierarchical
        # path (default "."). A lettered-part labeller declares " ".
        # This labeller's own `parent_separator` overrides it, so an
        # asset can join "1-1" under a clause whose subclauses stay "1.1".
        separator = labeller.parent_separator
        separator = parent&.labeller&.hierarchical_separator if separator.nil?
        separator = "." if separator.nil?
        # An element with an explicit number uses it verbatim as its
        # sequence value and takes no sequence position; an all-digit
        # number still moves the counter so the next sibling follows on
        # from it.
        if element.number.nil?
          position = increment_counter(label_carrier, labeller, parent_hier)
          raw = sequence_raw(labeller, position)
        else
          take_explicit(label_carrier, labeller, parent_hier, element.number)
          position = nil
          raw = element.number
        end
        entry = Entry.new(
          element: element,
          type: element.type.to_s,
          labeller: labeller,
          labeller_name: @resolved.instance_name_of(labeller),
          context_name: context_name,
          carrier_object_id: label_carrier[:element].object_id,
          carrier_entry: scope_association && scope_association[:entry],
          position: position,
          raw_value: raw,
          parent_hier: parent_hier,
          parent_entry: parent,
          hierarchical: join_hierarchical(parent_hier, raw, separator),
        )
        # A self-associated element is its own scope instance: `%parent`
        # resolves to its own label.
        if scope_association && scope_association[:element].equal?(element)
          scope_association[:entry] = entry
          entry.carrier_entry = entry
        end
        @plan << entry
        entry
      end

      # The nearest ancestor element labeled by this labeller's parent
      # labeller: it supplies the `%pn` value (its hierarchical label)
      # and anchors the hierarchical counter scope. Falls back to the
      # nearest ancestor entry of the parent labeller's element type —
      # an enclosing figure labeled by the annex figure labeller still
      # supplies a subfigure's `%pn` across flavor bindings.
      def find_parent_entry(labeller, ancestors)
        parent_name = labeller.parent
        return nil if parent_name.nil? || parent_name.empty?

        parent_labeller = @resolved.profile.labeller(parent_name)
        unless parent_labeller
          raise Kaleidl::ResolutionError,
            "labeller #{@resolved.instance_name_of(labeller).inspect} " \
            "references undefined parent labeller #{parent_name.inspect}"
        end
        chain = @resolved.ancestor_chain(@resolved.instance_name_of(labeller))
        ancestors.reverse_each do |frame|
          entry = frame[:entry]
          return entry if entry && chain.include?(entry.labeller_name)
        end
        ancestors.reverse_each do |frame|
          entry = frame[:entry]
          return entry if entry && entry.type == parent_labeller.type
        end
        nil
      end

      # The position of the element in its context: the count of like-
      # labeled elements under the same carrier, restarted per
      # hierarchical scope.
      def increment_counter(carrier, labeller, parent_hier)
        key = counter_key(carrier[:element].object_id,
          @resolved.instance_name_of(labeller), parent_hier)
        @counts[key] += 1
        @totals[key] += 1
        @totals[key]
      end

      def take_explicit(carrier, labeller, parent_hier, number)
        key = counter_key(carrier[:element].object_id,
          @resolved.instance_name_of(labeller), parent_hier)
        @counts[key] += 1
        if number.match?(/\A[0-9]+\z/)
          @totals[key] = number.to_i
        end
      end

      def counter_key(carrier_id, labeller_name, parent_hier)
        [carrier_id, labeller_name, parent_hier.to_s]
      end

      def sequence_raw(labeller, position)
        return if labeller.sequence.nil? || labeller.sequence.empty?

        @resolved.sequence_value(labeller.sequence, position)
      end

      def join_hierarchical(parent_hier, raw, separator = ".")
        return parent_hier if parent_hier && raw.nil?
        return raw if parent_hier.nil?

        "#{parent_hier}#{separator}#{raw}"
      end

      # MN 112 step 3: template selection (the first condition that
      # holds, else the first unconditional, else the first), then
      # rendering with the sequence value, the parent-labeller value and
      # the carrier element's label. Once every entry has rendered, the
      # `%target…` markers resolve against the completed label map and
      # the rendered anchors take document-unique forms.
      def render
        @plan.each { |entry| render_entry(entry) }
        resolve_targets
        build_results
      end

      # Builds the result's labels in document (plan) order, assigning
      # unique anchors; entries flagged in `failed` (the elements that
      # failed rendering in a label report) are left out.
      def build_results(failed = nil)
        assigned = {}
        @plan.each_with_index do |entry, index|
          next if failed && failed[index]

          anchor = unique_anchor(entry.anchor, assigned)
          @result.add(build_label(entry, entry.labeller, anchor))
        end
      end

      # Renders one plan entry's local and global label strings and its
      # anchor pattern.
      def render_entry(entry)
        labeller = entry.labeller
        total = @counts.fetch(counter_key(entry.carrier_object_id,
          entry.labeller_name, entry.parent_hier), 1)
        local_template = select_template(Array(labeller.template), total)
        raise Kaleidl::ResolutionError,
          "labeller #{entry.labeller_name.inspect} has no label template" unless local_template

        bindings = base_bindings(entry)
        entry.local = Renderer.render(
          local_template.pattern, bindings.merge(pattern: local_template.pattern)
        )
        globals = Array(labeller.global_template)
        entry.global = if globals.empty?
          entry.local
        else
          global_template = select_template(globals, total)
          Renderer.render(
            global_template.pattern,
            bindings.merge(pattern: global_template.pattern, self: entry.local),
          )
        end
        entry.anchor = render_anchor(entry, labeller, bindings)
      end

      # The anchor pattern (kaleidl/kaleidl-rs#136), rendered after the
      # local label with the local template's bindings and `self` the
      # element's rendered local label. An empty rendering assigns no
      # anchor (not an error); `%target…` markers resolve later with
      # the rest of the entry's text.
      def render_anchor(entry, labeller, bindings)
        pattern = labeller.anchor
        return nil if pattern.nil? || pattern.empty?

        rendered = Renderer.render(
          pattern, bindings.merge(pattern: pattern, self: entry.local)
        )
        rendered.empty? ? nil : rendered
      end

      # The document-unique anchor for a rendered anchor string: the
      # first occurrence keeps the base form, a later occurrence takes
      # the first unused `base-2`, `base-3`, ...; an empty (or absent)
      # rendering assigns no anchor.
      def unique_anchor(base, assigned)
        return nil if base.nil? || base.empty?

        unless assigned.key?(base)
          assigned[base] = true
          return base
        end

        suffix = 2
        candidate = "#{base}-#{suffix}"
        while assigned.key?(candidate)
          suffix += 1
          candidate = "#{base}-#{suffix}"
        end
        assigned[candidate] = true
        candidate
      end

      # Substitutes the `%target…` markers (kaleidl/kaleidl-rs#103) from
      # the completed label map: an id lookup over the labeled elements
      # (the same map labels_by_element_id exposes), so a forward
      # reference — the target labeled later in the walk — and a
      # reference across a collection's parts resolve the same way. A
      # target whose own label carries a marker resolves recursively; a
      # cycle is an error.
      def resolve_targets
        has_markers = @plan.any? { |entry| entry_has_target_markers?(entry) }
        return unless has_markers

        resolver = target_resolver(@plan.each_index.to_a)
        resolved = @plan.map do |entry|
          [resolver.expand(entry.local), resolver.expand(entry.global),
           resolver.expand(entry.anchor)]
        end
        @plan.each_with_index do |entry, index|
          entry.local, entry.global, entry.anchor = resolved[index]
        end
      end

      # The error-tolerant target resolution of {#label_report}: entries
      # whose markers fail are dropped, and the surviving entries resolve
      # again against the surviving set, so an element that depends on a
      # failed element's target fails the same way. Failed entries are
      # recorded in `failed` and `errors`.
      def resolve_targets_recovering(failed, errors)
        usable = @plan.each_index.reject { |index| failed[index] }
        loop do
          resolver = target_resolver(usable)
          resolved = {}
          new_failures = []
          usable.each do |index|
            entry = @plan[index]
            next unless entry_has_target_markers?(entry)

            begin
              resolved[index] = [
                resolver.expand(entry.local),
                resolver.expand(entry.global),
                resolver.expand(entry.anchor),
              ]
            rescue Kaleidl::Error => e
              new_failures << [index, e]
            end
          end
          if new_failures.empty?
            resolved.each do |index, values|
              entry = @plan[index]
              entry.local, entry.global, entry.anchor = values
            end
            break
          end

          new_failures.each do |index, error|
            usable.delete(index)
            failed[index] = true
            entry = @plan[index]
            errors[index] = label_error(entry, error)
            clear_entry(entry)
          end
        end
      end

      # A TargetResolver over the plan entries at `indices` (the failed
      # entries of a label report are left out of the id index).
      def target_resolver(indices)
        index_of = {}.compare_by_identity
        by_id = {}
        @plan.each_with_index { |entry, index| index_of[entry] = index }
        indices.each do |index|
          entry = @plan[index]
          id = entry.element.id
          by_id[id] = index unless id.nil? || id.empty?
        end
        TargetResolver.new(
          by_id: by_id,
          local: @plan.map(&:local),
          global: @plan.map(&:global),
          hierarchical: @plan.map(&:hierarchical),
          carrier: @plan.map do |entry|
            entry.carrier_entry && index_of[entry.carrier_entry]
          end,
        )
      end

      def entry_has_target_markers?(entry)
        Renderer.target_marker?(entry.local) ||
          Renderer.target_marker?(entry.global) ||
          Renderer.target_marker?(entry.anchor)
      end

      def clear_entry(entry)
        entry.local = nil
        entry.global = nil
        entry.anchor = nil
      end

      def label_error(entry, error)
        element = entry&.element&.id
        element = nil if element.nil? || element.empty?
        LabelError.new(
          element: element,
          code: Kaleidl.error_code(error),
          message: error.message.to_s,
        )
      end

      def select_template(templates, total)
        templates.find { |template| template.condition&.evaluate(total) } ||
          templates.find { |template| template.condition.nil? } ||
          templates.first
      end

      def base_bindings(entry)
        {
          n: entry.raw_value,
          pn: entry.parent_hier,
          h: entry.hierarchical,
          parent: entry.carrier_entry&.global,
          target: entry.element.target,
          labels: @labels,
        }
      end

      def build_label(entry, labeller, anchor = nil)
        label = Kaleidl::Label.new(
          value: entry.local,
          global_value: entry.global,
          hierarchical: entry.hierarchical,
          sequence_value: entry.raw_value,
          position: entry.position,
          labeller_id: labeller.id,
          content_element: entry.element.id,
          anchor: anchor,
        )
        label.element = entry.element
        label
      end

      # Expands the `%target…` markers of one labeling run against the
      # plan's label map (kaleidl/kaleidl-rs#103): a marker names a
      # target element id and a label form; the form resolves
      # recursively so a target that is itself a reference resolves too.
      # `stack` holds the (entry, form) pair being expanded for cycle
      # detection, `cache` the forms already expanded.
      class TargetResolver
        MALFORMED = "malformed target marker in a rendered label"
        private_constant :MALFORMED

        def initialize(by_id:, local:, global:, hierarchical:, carrier:)
          @by_id = by_id
          @local = local
          @global = global
          @hierarchical = hierarchical
          @carrier = carrier
          @cache = {}
          @stack = []
        end

        def expand(text)
          return text unless Renderer.target_marker?(text)

          out = +""
          rest = text
          while (at = rest.index(Renderer::TARGET_MARKER_OPEN))
            out << rest[0, at]
            after = rest[(at + 1)..]
            sep = after.index(Renderer::TARGET_MARKER_SEP)
            raise Kaleidl::ResolutionError, MALFORMED if sep.nil?

            form = after[0, sep]
            unless Renderer::TARGET_FORMS.include?(form)
              raise Kaleidl::ResolutionError, MALFORMED
            end
            after_sep = after[(sep + 1)..]
            close = after_sep.index(Renderer::TARGET_MARKER_CLOSE)
            raise Kaleidl::ResolutionError, MALFORMED if close.nil?

            id = after_sep[0, close]
            out << value(id, form)
            rest = after_sep[(close + 1)..]
          end
          out << rest
          out
        end

        private

        def value(id, form)
          index = @by_id[id]
          unless index
            raise Kaleidl::ResolutionError,
              "target reference names no labeled element: #{id.inspect}"
          end

          key = [index, form]
          return @cache[key] if @cache.key?(key)
          if @stack.include?(key)
            raise Kaleidl::ResolutionError,
              "cyclic target reference through element #{id.inspect}"
          end

          raw = raw_value(index, id, form)
          @stack.push(key)
          expanded = begin
            expand(raw)
          ensure
            @stack.pop
          end
          @cache[key] = expanded
        end

        def raw_value(index, id, form)
          case form
          when "reference"
            @global[index].to_s
          when "assignment"
            @local[index].to_s
          when "hierarchical"
            hierarchical = @hierarchical[index]
            if hierarchical.nil?
              raise Kaleidl::ResolutionError,
                "template uses %target_h but the target element " \
                "#{id.inspect} has no hierarchical label"
            end

            hierarchical
          when "parent"
            carrier = @carrier[index]
            carrier ? @global[carrier].to_s : ""
          end
        end
      end
    end
  end
end
