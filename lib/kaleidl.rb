# frozen_string_literal: true

require "lutaml/model"
require "rhoella"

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

  # Parses an LML profile source string (the textual realization) — the
  # same module-level entry the native runtime exposes. An `import` in
  # the source has no file directory to resolve from and is an error
  # (use `load_profile` for a file or `load_lml_with_base`).
  def load_lml(source)
    ProfileLoader.load_lml(source)
  end

  # Parses an LML profile source string with a base directory its
  # `import "path"` directives resolve from — the string form of
  # `load_profile` (kaleidl/kaleidl-rs#87).
  def load_lml_with_base(source, base_path)
    ProfileLoader.load_lml_with_base(source, base_path)
  end

  # Parses a YAML profile source string (the YAML realization) — the
  # same module-level entry the native runtime exposes.
  def load_yaml(source)
    ProfileLoader.load_yaml(source)
  end

  # Publishes the global read-only tier for Ractors — the Context
  # architecture of the gem's Ractor safety: global read-only content is
  # built in the main Ractor and shared, per-Ractor Context is not shared.
  # Here that tier is rhoella's sealed package directories and its native
  # core (so worker Ractors can render labels through rhoella) and the
  # gem's own builtin data and sequence registry caches (built and made
  # shareable). Called at require; safe to call again.
  def publish_ractor_state!
    if Rhoella.respond_to?(:publish_ractor_state!)
      Rhoella.publish_ractor_state!
    elsif defined?(Rhoella::Cldr)
      ENV["RHOELLA_CLDR_DATA"] ||= Rhoella::Cldr.resolved_package_dir.to_s
    end
    Builtins.data
    Sequences::Registry.defaults
    nil
  end
end

# Publish the global read-only tier at require (rhoella state, shareable
# builtin caches): a worker Ractor cannot set the module ivars that
# memoize them, so it must find them populated.
Kaleidl.publish_ractor_state!
