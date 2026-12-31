# frozen_string_literal: true

require "spec_helper"
require "json"

# The compiled-profile cache (kaleidl/kaleidl-rs#86): a profile compiled
# by `profile_to_compiled` / `Profile#to_compiled` reloads through
# `load_profile_compiled` as the identical Profile — for both
# realizations — labels identically, and is refused when its schema tag
# is unknown or its content would not pass the loaders' validation.
RSpec.describe "the compiled-profile form (kaleidl/kaleidl-rs#86)" do
  let(:iso_lml) { File.expand_path("fixtures/iso_iec_label_style.lml", __dir__) }
  let(:iso_yaml) { File.expand_path("fixtures/iso_iec_label_style_spec_yaml.yaml", __dir__) }

  def clauses_profile
    <<~LML
      instance Style < LabelStyle {
        name = "Compiled"
        labellers = [ClauseLabeller]
        contexts = [DocumentContext]
        templates = [ClauseLabelTemplate]
        sequences = [DecimalNumericSequence]
      }
      instance DocumentContext < LabelContext { name = "document" }
      instance ClauseLabelTemplate < LabelTemplate {
        pattern = "Clause %n"
      }
      instance ClauseLabeller < Labeller {
        id = "clause_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(DocumentContext)
        type = "clause"
        anchor = "clause-%h"
        template = ref:(ClauseLabelTemplate)
      }
    LML
  end

  def tree(root = "doc", children = [Kaleidl::ContentElement.new(id: "c1", type: "clause")])
    Kaleidl::ContentElement.new(id: root, type: "document",
      label_context: "DocumentContext", children: children)
  end

  it "round-trips both realizations through the compiled bytes" do
    [iso_yaml, iso_lml].each do |path|
      profile = Kaleidl.load_profile(path)
      compiled = profile.to_compiled

      expect(compiled).to be_frozen
      expect(JSON.parse(compiled)["schema"]).to eq("kaleidl-profile-compiled/1")
      expect(Kaleidl::COMPILED_PROFILE_SCHEMA).to eq("kaleidl-profile-compiled/1")
      expect(Kaleidl.profile_to_compiled(profile)).to eq(compiled)
      expect(Kaleidl.load_profile_compiled(compiled)).to eq(profile)
    end
  end

  it "writes a compact envelope of {name, type, properties} instances with {ref:} references" do
    compiled = JSON.parse(Kaleidl.load_profile(iso_lml).to_compiled)
    expect(compiled.keys).to eq(%w[schema instances])
    expect(compiled["instances"].first).to include("name" => "ISOIECLabelStyle", "type" => "LabelStyle")
    expect(compiled["instances"].first["properties"].keys).to eq(
      %w[name definition labellers sequences templates contexts]
    )
    # Quoted strings that are not references stay strings; references are
    # {ref: Name} mappings.
    expect(compiled["instances"].first["properties"]["labellers"])
      .to include("id:clause_labeller")
    expect(compiled["instances"].first["properties"]["sequences"])
      .to eq([{ "ref" => "DecimalNumericSequence" },
              { "ref" => "AlphaLowerNumericSequence" },
              { "ref" => "AlphaUpperNumericSequence" },
              { "ref" => "RomanLowerNumericSequence" }])
    labeller = compiled["instances"].find { |i| i["name"] == "ClauseLabeller" }
    expect(labeller["properties"]["sequence"]).to eq("ref" => "DecimalNumericSequence")
    expect(labeller["properties"]["template"]).to eq("ref" => "ClauseLabelTemplate")
  end

  it "writes the same bytes for the same profile and for its reloaded cache" do
    profile = Kaleidl.load_profile(iso_lml)
    compiled = profile.to_compiled
    expect(Kaleidl.profile_to_compiled(profile)).to eq(compiled)
    reloaded = Kaleidl.load_profile_compiled(compiled)
    expect(Kaleidl.profile_to_compiled(reloaded)).to eq(compiled)
  end

  it "labels exactly like the source profile it was compiled from" do
    profile = Kaleidl.load_lml(clauses_profile)
    compiled = Kaleidl.load_profile_compiled(profile.to_compiled)

    source_result = Kaleidl::Runtime::Engine.new(profile).label(tree)
    compiled_result = Kaleidl::Runtime::Engine.new(compiled).label(tree)
    expect(compiled_result.manifest).to eq(source_result.manifest)
    expect(compiled_result.manifest["c1"]).to include(
      "assignment" => "Clause 1", "reference" => "Clause 1",
      "hierarchical" => "1", "anchor" => "clause-1",
      "labeller_id" => "clause_labeller"
    )
  end

  it "labels identically from the compiled form of the YAML realization" do
    from_yaml = Kaleidl.load_profile(iso_yaml)
    compiled = Kaleidl.load_profile_compiled(from_yaml.to_compiled)
    tree = Kaleidl::ContentElement.new(
      id: "doc", type: "document", label_context: "DocumentContext",
      children: [Kaleidl::ContentElement.new(
        id: "c1", type: "clause", label_context: "ClauseContext",
        children: [Kaleidl::ContentElement.new(id: "s1", type: "subclause")]
      )]
    )
    source_result = Kaleidl::Runtime::Engine.new(from_yaml).label(tree)
    compiled_result = Kaleidl::Runtime::Engine.new(compiled).label(tree)
    expect(compiled_result.manifest).to eq(source_result.manifest)
    expect(compiled_result.manifest["c1"]).to include(
      "assignment" => "1", "reference" => "Clause 1"
    )
    expect(compiled_result.manifest["s1"]).to include("assignment" => "1.1")
  end

  it "refuses a foreign schema tag" do
    compiled = JSON.parse(Kaleidl.load_profile(iso_lml).to_compiled)
    compiled["schema"] = "kaleidl-profile-compiled/2"
    expect { Kaleidl.load_profile_compiled(JSON.generate(compiled)) }
      .to raise_error(Kaleidl::ParseError, /unsupported compiled profile schema/)
  end

  it "refuses bytes that are not a compiled profile" do
    ["{}", "not json", "", "[]"].each do |source|
      expect { Kaleidl.load_profile_compiled(source) }
        .to raise_error(Kaleidl::ParseError, /compiled profile parse failed|schema/)
    end
  end

  it "applies the loaders' validation to a hand-edited cache" do
    compiled = JSON.parse(Kaleidl.load_profile(iso_lml).to_compiled)
    labeller = compiled["instances"].find { |instance| instance["type"] == "Labeller" }
    labeller["properties"]["sequence"] = { "ref" => "NoSuchSequence" }
    expect { Kaleidl.load_profile_compiled(JSON.generate(compiled)) }
      .to raise_error(Kaleidl::ResolutionError, /NoSuchSequence/)
  end

  it "refuses duplicate instance names in a hand-edited cache" do
    compiled = JSON.parse(Kaleidl.load_profile(iso_lml).to_compiled)
    compiled["instances"] << compiled["instances"].first
    expect { Kaleidl.load_profile_compiled(JSON.generate(compiled)) }
      .to raise_error(Kaleidl::ParseError, /duplicate instance name/)
  end

  it "refuses a non-profile argument to profile_to_compiled" do
    expect { Kaleidl.profile_to_compiled("not a profile") }
      .to raise_error(Kaleidl::Error, /Kaleidl::Profile/)
  end
end
