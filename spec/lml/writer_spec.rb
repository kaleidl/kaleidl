# frozen_string_literal: true

require "spec_helper"

# MN 112 "Label style realizations": the LML writer turns a loaded
# profile into an LML document that parses back to the same instance
# data, whatever realization the profile was loaded from.
RSpec.describe "Kaleidl::Profile#to_lml" do
  def records(profile)
    out = { "style" => profile.style }
    profile.labeller_names.each { |n| out["labeller:#{n}"] = profile.labeller(n) }
    profile.context_names.each { |n| out["context:#{n}"] = profile.context(n) }
    profile.template_names.each { |n| out["template:#{n}"] = profile.template(n) }
    profile.sequence_names.each { |n| out["sequence:#{n}"] = profile.sequence(n) }
    out
  end

  def round_trip(profile)
    reparsed = Kaleidl::ProfileLoader.load_lml(profile.to_lml)
    expect(records(reparsed)).to eq(records(profile))
    reparsed
  end

  it "writes the canonical instance Name < Type header and ref:(Name) references" do
    path = File.expand_path("../fixtures/gb_2020_label_style.yaml", __dir__)
    text = Kaleidl::ProfileLoader.load_file(path).to_lml
    expect(text).to include("instance GB2020LabelStyle < LabelStyle {")
    expect(text).to include("sequence = ref:(DecimalNumericSequence)")
    expect(text).to include("template = ref:(ClauseLabelTemplate)")
  end

  it "writes an array of references and an inline block for a template condition" do
    path = File.expand_path("../fixtures/iso_iec_label_style_spec_yaml.yaml", __dir__)
    text = Kaleidl::ProfileLoader.load_file(path).to_lml
    expect(text).to include("template = [ref:(NoteSingleLabelTemplate), ref:(NoteMultipleLabelTemplate)]")
    expect(text).to include('condition = { type = "element_count_gt" threshold = 1 }')
  end

  it "writes a multiline definition as a prose block that keeps its newlines" do
    path = File.expand_path("../fixtures/iso_iec_label_style_spec_yaml.yaml", __dir__)
    profile = Kaleidl::ProfileLoader.load_file(path)
    text = profile.to_lml
    expect(text).to include("definition {\n")
    expect(round_trip(profile).style.definition).to eq(profile.style.definition)
  end

  it "quotes string values and keeps them strings on the round trip" do
    profile = Kaleidl::ProfileLoader.load_file(
      File.expand_path("../fixtures/gb_2020_label_style.yaml", __dir__),
    )
    expect(profile.to_lml).to include('pattern = "')
    reparsed = round_trip(profile)
    expect(reparsed.template_names).to eq(profile.template_names)
  end

  it "round-trips every spec fixture profile, from either realization" do
    fixtures = Dir[File.expand_path("../fixtures/*.{lml,yaml}", __dir__)]
    expect(fixtures).not_to be_empty
    fixtures.each do |path|
      profile = Kaleidl::ProfileLoader.load_file(path)
      round_trip(profile)
    end
  end

  it "round-trips every testsuite vector profile pair, from both realizations" do
    candidates = [
      ENV.fetch("KALEIDL_TESTSUITE", nil),
      File.expand_path("../../../kaleidl-testsuite", __dir__),
      File.expand_path("../../kaleidl-testsuite", __dir__),
    ].compact
    suite = candidates.find do |dir|
      Dir.exist?(File.join(dir, "vectors", "profiles"))
    end
    skip "testsuite checkout not present (set KALEIDL_TESTSUITE)" unless suite

    files = Dir[File.join(suite, "vectors", "profiles", "*.{lml,yaml}")]
    expect(files).not_to be_empty
    files.each do |path|
      profile = Kaleidl::ProfileLoader.load_file(path)
      round_trip(profile)
    end
  end

  it "is deterministic: serializing a reparsed profile yields the same LML" do
    path = File.expand_path("../fixtures/gb_2020_label_style.yaml", __dir__)
    profile = Kaleidl::ProfileLoader.load_file(path)
    first = profile.to_lml
    expect(Kaleidl::ProfileLoader.load_lml(first).to_lml).to eq(first)
  end

  it "refuses a profile that was never parsed from a realization" do
    profile = Kaleidl::Profile.new(style: Kaleidl::LabelStyle.new(name: "x"))
    expect { profile.to_lml }.to raise_error(Kaleidl::Error, /no parsed LML instances/)
  end
end
