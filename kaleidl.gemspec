# frozen_string_literal: true

require_relative "lib/kaleidl/version"

Gem::Specification.new do |spec|
  spec.name = "kaleidl"
  spec.version = Kaleidl::VERSION
  spec.authors = ["Ronald Tse"]
  spec.email = ["ronald.tse@ribose.com"]

  spec.summary = "Label Auto-assignment Definition Language (LADL) engine"
  spec.description = <<~DESCRIPTION
    Declarative auto-numbering and labeling engine implementing MN 112
    (Label Auto-assignment Definition Language, LADL). Parses labeling
    style profiles written in the LutaML instance syntax and evaluates
    labels, numbers and sequences against a content tree over the three
    LADL model trees: the content tree, the context tree and the
    labeller tree.
  DESCRIPTION
  spec.homepage = "https://github.com/kaleidl/kaleidl"
  spec.license = "MIT"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/releases"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.required_ruby_version = ">= 3.1"

  spec.files = Dir["lib/**/*.lml"] + Dir["lib/**/*.rb"] +
    Dir["lib/**/*.json"] + Dir["exe/*"] +
    Dir["LICENSE.txt"] + Dir["README.adoc"]
  spec.bindir = "exe"
  spec.executables = ["kaleidl"]
  spec.require_paths = ["lib"]

  spec.add_dependency "precono", "~> 0.1"
  spec.add_dependency "rhoella", "~> 0.3.83"
  spec.add_dependency "rhoella-cldr", "~> 0.2.44"
  spec.add_dependency "lutaml", "~> 0.12.48"

  spec.add_development_dependency "rake", "~> 13"
  spec.add_development_dependency "rspec", "~> 3"
end
