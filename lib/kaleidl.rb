# frozen_string_literal: true

require "lutaml/model"
require "precono"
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
  autoload :YamlLoader, "kaleidl/yaml_loader"
  autoload :CompiledProfile, "kaleidl/compiled_profile"
  autoload :Lint, "kaleidl/lint"
  autoload :DocumentLint, "kaleidl/document_lint"
  autoload :DocumentFinding, "kaleidl/document_lint"

  # The convention profile library (the testsuite's data/conventions.json)
  # backing `kaleidl profile list` and `kaleidl init`.
  autoload :Conventions, "kaleidl/conventions"

  # The Metanorma flavor profile library (the testsuite's data/flavors.json)
  # backing `kaleidl profile list --flavors` and `kaleidl init --flavor`.
  autoload :Flavors, "kaleidl/flavors"

  # The `kaleidl` command line (exe/kaleidl).
  autoload :CLI, "kaleidl/cli"

  # The schema tag of the compiled-profile form (kaleidl/kaleidl-rs#86):
  # what {Kaleidl.profile_to_compiled} writes and
  # {Kaleidl.load_profile_compiled} accepts.
  COMPILED_PROFILE_SCHEMA = "kaleidl-profile-compiled/1"

  # Default sequences provided by the runtime (MN 112 "NumericSequence")
  autoload :Builtins, "kaleidl/builtins"
  autoload :Sequences, "kaleidl/sequences"

  # Labeling engine
  autoload :Runtime, "kaleidl/runtime"

  # Precono diagnostics and channels (kaleidl/kaleidl#114)
  autoload :PRECONO_PROFILE, "kaleidl/precono"
  autoload :PRECONO_CHANNELS, "kaleidl/precono"
  autoload :PRECONO_CLASSIFICATION, "kaleidl/precono"
  autoload :LINT_CODES, "kaleidl/precono"
  autoload :DOCUMENT_LINT_CODES, "kaleidl/precono"
  autoload :NullHandler, "kaleidl/precono"
  autoload :ChannelLogger, "kaleidl/precono"

  module_function

  # Loads a LADL profile from a file path, dispatching on the
  # realization: `.lml` (the LML realization) or `.yaml`/`.yml` (the
  # YAML realization) — MN 112 "Label style realizations" defines both
  # as equally valid, and equivalent realizations derive the same
  # instance data. The engine ships NO bundled profiles: per the
  # release plan, each flavor profile lives in its flavor gem and each
  # taste profile in metanorma-taste.
  def load_profile(path)
    profile = ProfileLoader.load_file(path)
    log("kaleidl.profile", "debug", "profile loaded",
        attributes: { "path" => path.to_s })
    profile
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

  # Compiles +profile+ into the cache form (kaleidl/kaleidl-rs#86): a
  # compact JSON `kaleidl-profile-compiled/1` envelope the loaders read
  # without the grammar. A frozen String carrying the core's bytes, so
  # the same file loads in every runtime.
  def profile_to_compiled(profile)
    CompiledProfile.encode(profile).freeze
  end

  # Loads a compiled profile (the inverse of {profile_to_compiled}) → a
  # {Kaleidl::Profile}. Refuses a foreign schema tag and anything the
  # loaders refuse — a duplicate instance name, an unresolved `{ref:}` —
  # so a stale or hand-edited cache never labels differently from its
  # source.
  def load_profile_compiled(source)
    CompiledProfile.decode(source)
  end

  # The engine version: the pure-Ruby reference is its own engine, so
  # this is the gem's {VERSION} (the same line the CLI's `version`
  # command reports).
  def version
    VERSION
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

  # The Precono profile fragment of the kaleidl library (Precono schema
  # 0.3.0): source "kaleidl", the KALEIDL_* diagnostic codes and
  # extensions, and the declared channel kaleidl.profile. A host
  # aggregates the profiles of its providers into one Precono::Registry.
  def precono_profile
    PRECONO_PROFILE
  end

  # The channels the kaleidl library declares (the profile's `channels`).
  def precono_channels
    PRECONO_CHANNELS
  end

  # The Precono::Diagnostic record for a Kaleidl failure: the class's
  # code (KALEIDL_PARSE_ERROR, KALEIDL_RESOLUTION_ERROR,
  # KALEIDL_SEQUENCE_EXHAUSTED — KALEIDL_ERROR otherwise), severity
  # "error", message the exception message, source "kaleidl" and the
  # library's internal classification. The error classes also carry
  # `#diagnostic`.
  def diagnostic_for(error)
    Precono::Diagnostic.new(
      code: error_code(error),
      severity: "error",
      message: error.message.to_s,
      source: "kaleidl",
      classification: PRECONO_CLASSIFICATION,
    )
  end

  # The KALEIDL_* diagnostic code a Kaleidl error maps to: the error
  # class's code (KALEIDL_PARSE_ERROR, KALEIDL_RESOLUTION_ERROR,
  # KALEIDL_SEQUENCE_EXHAUSTED — KALEIDL_ERROR otherwise).
  def error_code(error)
    case error
    when ParseError then "KALEIDL_PARSE_ERROR"
    when ResolutionError then "KALEIDL_RESOLUTION_ERROR"
    when SequenceExhaustedError then "KALEIDL_SEQUENCE_EXHAUSTED"
    else "KALEIDL_ERROR"
    end
  end

  # Lints a loaded profile (kaleidl/kaleidl-rs#101): the findings a
  # reviewer wants before a profile ships, as an Array of Hashes — +code+
  # (+unreachable_instance+, +context_without_labeller+,
  # +labeller_without_template+, +duplicate_labeller_id+,
  # +sequence_shadows_builtin+), +severity+ ("error" or "warning"),
  # +instance+ (the instance name, or nil) and +message+ — most severe
  # first. Computed from the profile alone; no document is needed.
  def lint(profile)
    Lint.findings(profile)
  end

  # The lint findings of {#lint} as Precono::Diagnostic values, one per
  # finding: the finding code maps to a KALEIDL_* profile code, its
  # severity and message are the finding's, and its instance is carried as
  # the kaleidl.instance metadata extension. An unreachable_instance
  # finding carries a Precono fix — a safe deletion whose abstract
  # Location names the instance by symbol.
  def lint_diagnostics(profile)
    lint(profile).map { |finding| diagnostic_for_finding(finding) }
  end

  # The Precono::Diagnostic for one lint finding ({#lint_diagnostics}).
  def diagnostic_for_finding(finding)
    instance = finding["instance"]
    metadata = instance.nil? ? nil : { "kaleidl.instance" => instance.to_s }
    fix = nil
    if finding["code"] == "unreachable_instance" && !instance.nil?
      location = Precono::Location.new(symbol: instance.to_s)
      fix = {
        "applicability" => "safe",
        "rationale" => "Delete unreachable instance #{instance.to_s.inspect} from the profile.",
        "edits" => [{ "location" => location.to_h }],
      }
    end
    Precono::Diagnostic.new(
      code: LINT_CODES.fetch(finding["code"], "KALEIDL_ERROR"),
      severity: finding["severity"],
      message: finding["message"],
      source: "kaleidl",
      classification: PRECONO_CLASSIFICATION,
      metadata: metadata,
      fix: fix,
    )
  end

  # Document lint (kaleidl/kaleidl-rs#136): structural findings over a
  # content tree alone, no profile needed — an Array of DocumentFinding
  # values in depth-first pre-order, per element in the fixed rule order
  # missing_element_id, duplicate_element_id, self_target,
  # dangling_target.
  def lint_document(tree)
    DocumentLint.findings(tree)
  end

  # The document-lint findings as Precono::Diagnostic values, one per
  # finding: the finding code maps to its KALEIDL_* profile code, its
  # severity and message are the finding's, and its element id is
  # carried as the kaleidl.element metadata extension when present.
  def document_lint_diagnostics(findings)
    Array(findings).map { |finding| diagnostic_for_document_finding(finding) }
  end

  # The Precono::Diagnostic for one document-lint finding
  # ({#document_lint_diagnostics}).
  def diagnostic_for_document_finding(finding)
    element = finding.element
    metadata = element.nil? ? nil : { "kaleidl.element" => element.to_s }
    Precono::Diagnostic.new(
      code: DOCUMENT_LINT_CODES.fetch(finding.code, "KALEIDL_ERROR"),
      severity: finding.severity,
      message: finding.message,
      source: "kaleidl",
      classification: PRECONO_CLASSIFICATION,
      metadata: metadata,
    )
  end

  # The Precono::Diagnostic for one LabelError of an
  # {Runtime::Engine#label_report} run: its code, severity "error", its
  # message and the element id as the kaleidl.element metadata extension
  # when present.
  def diagnostic_for_label_error(error)
    element = error.element
    metadata = element.nil? ? nil : { "kaleidl.element" => element.to_s }
    Precono::Diagnostic.new(
      code: error.code,
      severity: "error",
      message: error.message.to_s,
      source: "kaleidl",
      classification: PRECONO_CLASSIFICATION,
      metadata: metadata,
    )
  end

  # The channel handler installed in this Ractor — a NullHandler (drops
  # every event) while the host has not installed one.
  def channel_handler
    Ractor.current[:kaleidl_channel_handler] || NullHandler::INSTANCE
  end

  # Installs the channel sink for this Ractor: an object whose `#handle`
  # takes a Precono::LogEvent. nil restores the NullHandler.
  def channel_handler=(handler)
    Ractor.current[:kaleidl_channel_handler] = handler
    Ractor.current[:kaleidl_channel_logger] = nil
    handler
  end

  # The per-Ractor channel logger: materialised from the frozen channel
  # declarations and this Ractor's handler (a logger is never shared
  # across Ractors).
  def channel_logger
    Ractor.current[:kaleidl_channel_logger] ||=
      ChannelLogger.new(PRECONO_CHANNELS, channel_handler)
  end

  # Emits a telemetry event on a declared channel — e.g.
  # `Kaleidl.log("kaleidl.profile", "debug", "profile loaded",
  # attributes: { "path" => path })`. Returns the Precono::LogEvent, or
  # nil when the channel is undeclared or the level is below the
  # channel's declared minimum.
  def log(channel, level, message = nil, attributes: nil)
    channel_logger.emit(channel, level, message, attributes: attributes)
  end
end

# Publish the global read-only tier at require (rhoella state, shareable
# builtin caches): a worker Ractor cannot set the module ivars that
# memoize them, so it must find them populated.
Kaleidl.publish_ractor_state!
