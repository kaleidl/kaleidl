# frozen_string_literal: true

require "json"

module Kaleidl
  # The convention profile library (kaleidl/kaleidl-testsuite#121):
  # ready-made labeling profiles for common document conventions, so
  # `kaleidl init <convention>` can start a profile from a real
  # convention instead of hand-written LML.
  #
  # The catalogue is embedded verbatim from the testsuite's
  # data/conventions.json (schema kaleidl-conventions/1, added in
  # kaleidl/kaleidl-testsuite commit 179e45f, "Add the convention
  # profile library (#121)", 2026-12-31). Re-copy it from the testsuite;
  # do not edit lib/kaleidl/conventions.json by hand.
  module Conventions
    # The schema tag lib/kaleidl/conventions.json carries.
    SCHEMA = "kaleidl-conventions/1"

    # One convention: its catalogue +id+, +title+ and +description+, and
    # the profile source in both realizations — +lml+ (the source of
    # truth) and +yaml+ (the realization, deriving the same instance
    # data). A value: the record and its String members are frozen.
    Convention = Struct.new(
      :id, :title, :description, :lml, :yaml, keyword_init: true
    ) do
      def initialize(*args, **kwargs)
        super
        members.each { |member| self[member].freeze if self[member].is_a?(String) }
        freeze
      end
    end

    CATALOGUE_PATH = File.expand_path("conventions.json", __dir__)

    # The conventions in catalogue order, read once from the embedded
    # JSON.
    ALL = begin
      document = JSON.parse(File.read(CATALOGUE_PATH))
      unless document["schema"] == SCHEMA
        raise Kaleidl::Error,
              "conventions: unsupported catalogue schema " \
              "#{document['schema'].inspect} (want #{SCHEMA.inspect})"
      end

      document["conventions"].map do |entry|
        Convention.new(
          id: entry["id"], title: entry["title"],
          description: entry["description"], lml: entry["lml"], yaml: entry["yaml"]
        )
      end.freeze
    end

    BY_ID = ALL.to_h { |convention| [convention.id, convention] }.freeze

    module_function

    # Every convention, in catalogue order (a frozen Array of frozen
    # {Convention} values).
    def all
      ALL
    end

    # The convention ids, in catalogue order.
    def ids
      ALL.map(&:id)
    end

    # The convention with the given +id+, or nil.
    def find(id)
      BY_ID[id]
    end
  end
end
