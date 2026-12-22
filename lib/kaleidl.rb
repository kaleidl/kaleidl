# frozen_string_literal: true

require "lutaml/model"
require "rhoella"

# Resolve rhoella's sealed package directories and seed its native core
# now, in the main Ractor, so worker Ractors can format labels too.
if Rhoella.respond_to?(:publish_ractor_state!)
  Rhoella.publish_ractor_state!
elsif defined?(Rhoella::Cldr)
  ENV["RHOELLA_CLDR_DATA"] ||= Rhoella::Cldr.resolved_package_dir.to_s
end

# LADL — the Label Auto-assignment Definition Language.
#
# A declarative modeling language for defining automatic label assignment
# across technical documentation and publishing systems, as specified in
# MN 112.
#
# The gem is organized around the three model trees of MN 112:
#
# * The content tree (Kaleidl::ContentElement) — the elements being labeled.
# * The context tree (Kaleidl::LabelContext) — the label contexts that scope
#   labeller counters.
# * The labeller tree (Kaleidl::Labeller) — hierarchical labellers that assign
#   labels to content elements.
#
# A profile (a LutaML `.lml` instance document) is loaded with
# Kaleidl::ProfileLoader into a Kaleidl::Profile, resolved into a
# Kaleidl::Runtime::Resolver, and evaluated against a content tree by the
# Kaleidl::Runtime::Engine.
module Kaleidl
  autoload :VERSION, "kaleidl/version"
  autoload :Error, "kaleidl/errors"
  autoload :ParseError, "kaleidl/errors"
  autoload :ResolutionError, "kaleidl/errors"
  autoload :SequenceExhaustedError, "kaleidl/errors"

  # Core models (MN 112 "Core models")
  autoload :LabelStyle, "kaleidl/label_style"
  autoload :LabelContext, "kaleidl/label_context"
  autoload :Labeller, "kaleidl/labeller"
  autoload :LabelTemplate, "kaleidl/label_template"
  autoload :LabelContextCondition, "kaleidl/label_context_condition"
  autoload :NumericSequence, "kaleidl/numeric_sequence"
  autoload :CharacterSequence, "kaleidl/character_sequence"
  autoload :ContentElement, "kaleidl/content_element"
  autoload :Label, "kaleidl/label"

  # Profile loading
  autoload :Lml, "kaleidl/lml"
  autoload :Profile, "kaleidl/profile"
  autoload :ProfileLoader, "kaleidl/profile_loader"

  # Default sequences provided by the runtime (MN 112 "NumericSequence")
  autoload :Builtins, "kaleidl/builtins"
  autoload :Sequences, "kaleidl/sequences"

  # Labeling engine
  autoload :Runtime, "kaleidl/runtime"

  module_function

  # Loads a LADL profile from a file path, dispatching on the
  # realization: `.lml` (the LML realization) or `.yaml`/`.yml` (the
  # YAML realization) — MN 112 "Label style realizations" defines both
  # as equally valid, and equivalent realizations derive the same
  # instance data. The engine ships NO bundled profiles: per the
  # release plan, each flavor profile lives in its flavor gem and each
  # taste profile in metanorma-taste.
  def load_profile(path)
    ProfileLoader.load_file(path)
  end
end

# Warm the shareable builtin caches in the main Ractor: a worker Ractor
# cannot set the module ivars that memoize them, so it must find them
# populated.
Kaleidl::Builtins.data
Kaleidl::Sequences::Registry.lookup(nil)
