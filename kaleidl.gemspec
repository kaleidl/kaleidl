# frozen_string_literal: true

require_relative "lib/kaleidl/version"

Gem::Specification.new do |spec|
  spec.name = "kaleidl"
  spec.version = Kaleidl::VERSION
  spec.authors = ["Ronald Tse"]
  spec.email = ["ronald.tse@ribose.com"]

  spec.summary = "Declarative document labeling and numbering engine (MN 112 / LADL)"
  spec.description = <<~DESCRIPTION
    Declarative document labeling and numbering engine implementing
    MN 112 (Label Auto-assignment Definition Language, LADL): clauses,
    annexes, figures, tables, notes, lists and cross-references, with
    multilingual label vocabularies and deterministic results across
    runtimes. Parses labeling style profiles written in the LutaML
    instance syntax and evaluates labels, numbers and sequences against
    a content tree over the three LADL model trees: the content tree,
    the context tree and the labeller tree.
  DESCRIPTION
  spec.homepage = "https://www.kaleidl.org"
  spec.license = "MIT"

  spec.metadata["homepage_uri"] = "https://www.kaleidl.org"
  spec.metadata["source_code_uri"] = "https://github.com/kaleidl/kaleidl"
  spec.metadata["changelog_uri"] = "https://github.com/kaleidl/kaleidl/releases"
  spec.metadata["bug_tracker_uri"] = "https://github.com/kaleidl/kaleidl/issues"
  spec.metadata["documentation_uri"] = "https://www.kaleidl.org/guide"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.required_ruby_version = ">= 3.1"

  spec.files = Dir["lib/**/*.lml"] + Dir["lib/**/*.rb"] +
    Dir["lib/**/*.json"] + Dir["exe/*"] +
    Dir["LICENSE.txt"] + Dir["README.adoc"]
  spec.bindir = "exe"
  spec.executables = ["kaleidl"]
  spec.require_paths = ["lib"]

  spec.add_dependency "precono", "~> 0.1"
  spec.add_dependency "rhoella", "~> 0.3.109"
  spec.add_dependency "rhoella-cldr", "~> 0.2.58"
  spec.add_dependency "lutaml", "~> 0.12"
  spec.add_dependency "moxml", "~> 0.7"

  spec.add_development_dependency "rake", "~> 13"
  spec.add_development_dependency "rspec", "~> 3"
end
