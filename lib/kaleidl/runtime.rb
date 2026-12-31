# frozen_string_literal: true

module Kaleidl
  module Runtime
    autoload :Resolver, "kaleidl/runtime/resolver"
    autoload :Engine, "kaleidl/runtime/engine"
    autoload :Renderer, "kaleidl/runtime/renderer"
    autoload :Result, "kaleidl/runtime/result"
    autoload :LabelReport, "kaleidl/runtime/label_report"
    autoload :LabelError, "kaleidl/runtime/label_report"
    autoload :Defaults, "kaleidl/runtime/defaults"
  end
end
