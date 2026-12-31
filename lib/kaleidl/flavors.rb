# frozen_string_literal: true

require "json"

module Kaleidl
  # The Metanorma flavor profile library (kaleidl/kaleidl-testsuite#133):
  # the 36 real label-style profiles the Metanorma flavors ship, so
  # `kaleidl profile list --flavors` and `kaleidl init --flavor <id>`
  # expose the profiles documents are actually labeled with.
  #
  # The catalogue is embedded verbatim from the testsuite's
  # data/flavors.json (schema kaleidl-flavors/1, added in
  # kaleidl/kaleidl-testsuite commit 58823db, "Add the Metanorma flavor
  # profile catalogue (data/flavors.json)", #133, 2026-12-31). Re-copy
  # it from the testsuite; do not edit lib/kaleidl/flavors.json by hand.
  module Flavors
    # The schema tag lib/kaleidl/flavors.json carries.
    SCHEMA = "kaleidl-flavors/1"

    # One flavor: its catalogue +id+, +title+ and +description+, and the
    # profile source in both realizations — +lml+ (the source of truth)
    # and +yaml+ (the realization, deriving the same instance data). A
    # value: the record and its String members are frozen.
    Flavor = Struct.new(
      :id, :title, :description, :lml, :yaml, keyword_init: true
    ) do
      def initialize(*args, **kwargs)
        super
        members.each { |member| self[member].freeze if self[member].is_a?(String) }
        freeze
      end
    end

    CATALOGUE_PATH = File.expand_path("flavors.json", __dir__)

    # The flavors in catalogue order, read once from the embedded JSON.
    ALL = begin
      document = JSON.parse(File.read(CATALOGUE_PATH))
      unless document["schema"] == SCHEMA
        raise Kaleidl::Error,
              "flavors: unsupported catalogue schema " \
              "#{document['schema'].inspect} (want #{SCHEMA.inspect})"
      end

      document["flavors"].map do |entry|
        Flavor.new(
          id: entry["id"], title: entry["title"],
          description: entry["description"], lml: entry["lml"], yaml: entry["yaml"]
        )
      end.freeze
    end

    BY_ID = ALL.to_h { |flavor| [flavor.id, flavor] }.freeze

    module_function

    # Every flavor, in catalogue order (a frozen Array of frozen
    # {Flavor} values).
    def all
      ALL
    end

    # The flavor ids, in catalogue order.
    def ids
      ALL.map(&:id)
    end

    # The flavor with the given +id+, or nil.
    def find(id)
      BY_ID[id]
    end
  end
end
