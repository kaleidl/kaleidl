# frozen_string_literal: true

module Kaleidl
  # One document-lint finding (kaleidl/kaleidl-rs#136): the rule's
  # stable code, its severity, the element id it names (nil when it
  # names none) and the message. The lutaml-model mappings give the
  # hash and JSON forms (`{code, severity, element, message}`, with
  # `element` null when absent); the JSON mapping emits the null.
  class DocumentFinding < Lutaml::Model::Serializable
    attribute :code, :string
    attribute :severity, :string
    attribute :element, :string
    attribute :message, :string

    hsh do
      map "code", to: :code
      map "severity", to: :severity
      map "element", to: :element, render_nil: :as_nil
      map "message", to: :message
    end

    json do
      map "code", to: :code
      map "severity", to: :severity
      map "element", to: :element, render_nil: :as_nil
      map "message", to: :message
    end

    # The finding as a Precono::Diagnostic ({Kaleidl.diagnostic_for_document_finding}).
    def diagnostic
      Kaleidl.diagnostic_for_document_finding(self)
    end
  end

  # Document lint (kaleidl/kaleidl-rs#136): structural findings over a
  # content tree alone — no profile needed. Every element is visited in
  # depth-first pre-order; per element the findings are emitted in a
  # fixed order:
  #
  # 1. +missing_element_id+ (warning) — the element has no id.
  # 2. +duplicate_element_id+ (error) — the id appeared on an earlier
  #    element in pre-order (the first occurrence reports nothing).
  # 3. +self_target+ (error) — the element's target is its own id.
  # 4. +dangling_target+ (error) — the element's target names no element
  #    id anywhere in the tree.
  module DocumentLint
    module_function

    # The findings for the content tree rooted at +tree+, in depth-first
    # pre-order with per-element findings in their fixed rule order.
    def findings(tree)
      elements = tree.each.to_a
      all_ids = {}
      elements.each do |element|
        id = element.id
        all_ids[id] = true if id.is_a?(String) && !id.empty?
      end

      seen = {}
      elements.each_with_object([]) do |element, result|
        id = element.id
        has_id = id.is_a?(String) && !id.empty?
        if has_id
          if seen[id]
            result << finding("duplicate_element_id", "error", id,
                              "Element id '#{id}' is used by more than one element.")
          end
          seen[id] = true
        else
          result << finding("missing_element_id", "warning", nil,
                            "Element of type '#{element.type}' has no id.")
        end

        target = element.target
        next if target.nil?

        if has_id && target == id
          result << finding("self_target", "error", id,
                            "Element '#{id}' targets itself.")
        end
        next if all_ids[target]

        message =
          if has_id
            "Element '#{id}' targets unknown element id '#{target}'."
          else
            "Element without id targets unknown element id '#{target}'."
          end
        result << finding("dangling_target", "error", has_id ? id : nil, message)
      end
    end

    def finding(code, severity, element, message)
      DocumentFinding.new(
        code: code,
        severity: severity,
        element: element,
        message: message,
      )
    end
  end
end
