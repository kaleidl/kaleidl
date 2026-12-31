# frozen_string_literal: true

module Kaleidl
  module Runtime
    # One element that failed while labeling under the error-tolerant
    # engine (kaleidl/kaleidl-rs#136): the element id (nil when the
    # element has no id), the KALEIDL_* diagnostic code and the error
    # message. The lutaml-model mappings give the hash and JSON forms
    # (`{element, code, message}`, with `element` null when absent).
    class LabelError < Lutaml::Model::Serializable
      attribute :element, :string
      attribute :code, :string
      attribute :message, :string

      hsh do
        map "element", to: :element, render_nil: :as_nil
        map "code", to: :code
        map "message", to: :message
      end

      json do
        map "element", to: :element, render_nil: :as_nil
        map "code", to: :code
        map "message", to: :message
      end

      # The failure as a Precono::Diagnostic ({Kaleidl.diagnostic_for_label_error}).
      def diagnostic
        Kaleidl.diagnostic_for_label_error(self)
      end
    end

    # The output of {Engine#label_report} (kaleidl/kaleidl-rs#136): the
    # labels of every element that rendered, and the per-element
    # failures in document/plan order.
    class LabelReport
      attr_reader :result, :errors

      def initialize(result:, errors: [])
        @result = result
        @errors = errors.freeze
      end

      # The report's errors as Precono::Diagnostic values, in order.
      def diagnostics
        errors.map(&:diagnostic)
      end
    end
  end
end
