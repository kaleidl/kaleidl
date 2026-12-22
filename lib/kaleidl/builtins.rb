# frozen_string_literal: true

require "json"

module Kaleidl
  # The runtime-independent MN 112 built-in definitions (builtins.json,
  # the mn112-builtins/1 SSOT shared by every runtime): the default
  # sequences, the labeling formats they render, and the default English
  # label vocabulary.
  module Builtins
    PATH = File.expand_path("builtins.json", __dir__)

    module_function

    def data
      @data ||= Ractor.make_shareable(JSON.parse(File.read(PATH, encoding: "UTF-8")))
    end

    def profile_schema
      data.fetch("profile_schema")
    end

    def profile_instance_types
      data.fetch("profile_instance_types")
    end

    def sequences
      data.fetch("sequences")
    end

    def formats
      data.fetch("formats")
    end

    def label_vocabulary
      data.fetch("label_vocabulary")
    end
  end
end
