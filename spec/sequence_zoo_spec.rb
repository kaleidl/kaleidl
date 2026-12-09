# frozen_string_literal: true

require "spec_helper"

# The sequence zoo coverage profile: the eight built-in registry
# sequences exercised by no other fixture (RomanUpper, Arabic LTR,
# Chinese, Korean, CyrillicLower, GreekUpper, GreekLower, Hebrew) plus
# the `base_sequence` knob (a NumericSequence built on the decimal base,
# counting by two from two), each bound to its own labeller over a
# shared DocumentContext with the bare-value template.
RSpec.describe "the sequence zoo profile" do
  def el(type, id, children = [], context: nil)
    Kaleidl::ContentElement.new(id: id, type: type, label_context: context,
                                children: children)
  end

  subject(:result) { Kaleidl::Runtime::Engine.new(Kaleidl.load_profile(profile_path)).label(tree) }

  let(:profile_path) do
    File.expand_path("fixtures/sequence_zoo_label_style.lml", __dir__)
  end

  # Every zoo labeller exercised twice, so positions 1 and 2 are both
  # asserted; all counters run document-wide under DocumentContext.
  let(:tree) do
    el("document", "doc", [
         el("clause", "c1"),
         el("clause", "c2"),
         el("annex", "a1"),
         el("annex", "a2"),
         el("figure", "f1"),
         el("figure", "f2"),
         el("table", "t1"),
         el("table", "t2"),
         el("formula", "fm1"),
         el("formula", "fm2"),
         el("note", "n1"),
         el("note", "n2"),
         el("example", "ex1"),
         el("example", "ex2"),
         el("footnote", "fn1"),
         el("footnote", "fn2"),
         el("bibliography_item", "b1"),
         el("bibliography_item", "b2"),
       ], context: "DocumentContext")
  end

  let(:locals) { result.labels_by_element_id.transform_values(&:value) }

  it "emits the full label map byte-exactly" do
    expect(locals).to eq(
      "c1" => "2", # Stepped (base_sequence = DecimalNumericSequence, +2)
      "c2" => "4",
      "a1" => "I", # RomanUpperNumericSequence
      "a2" => "II",
      "f1" => "١", # ArabicNumericSequence (LTR arabic-indic digits)
      "f2" => "٢",
      "t1" => "一", # ChineseNumericSequence
      "t2" => "二",
      "fm1" => "일", # KoreanNumericSequence
      "fm2" => "이",
      "n1" => "а", # CyrillicLowerCharacterSequence
      "n2" => "б",
      "ex1" => "Α", # GreekUpperCharacterSequence
      "ex2" => "Β",
      "fn1" => "α", # GreekLowerCharacterSequence
      "fn2" => "β",
      "b1" => "א", # HebrewNumericSequence
      "b2" => "ב",
    )
  end

  it "does not label the document root" do
    expect(result.local_for(tree)).to be_nil
  end

  it "carries the bare value as the reference form" do
    values = result.labels_by_element_id.transform_values(&:global_value)
    expect(values).to eq(locals)
  end

  describe "the YAML realization (MN 112 label style realizations)" do
    def instance_data(profile)
      data = { "style" => profile.style.to_hash }
      profile.labeller_names.sort.each do |name|
        data["labeller:#{name}"] = profile.labeller(name).to_hash
      end
      profile.context_names.sort.each do |name|
        data["context:#{name}"] = profile.context(name).to_hash
      end
      profile.template_names.sort.each do |name|
        data["template:#{name}"] = profile.template(name).to_hash
      end
      profile.sequence_names.sort.each do |name|
        data["sequence:#{name}"] = profile.sequence(name).to_hash
      end
      data
    end

    let(:yaml_profile) do
      Kaleidl::ProfileLoader.load_file(
        File.expand_path("fixtures/sequence_zoo_label_style.yaml", __dir__),
      )
    end

    it "derives the same instance data as the LML realization" do
      expect(instance_data(yaml_profile)).to eq(instance_data(Kaleidl.load_profile(profile_path)))
      expect(instance_data(yaml_profile).keys.size).to eq(13)
    end

    it "loads through Kaleidl.load_profile by extension" do
      lml = Kaleidl.load_profile(profile_path)
      expect(yaml_profile.style.name).to eq(lml.style.name)
      expect(yaml_profile.labeller_names).to eq(lml.labeller_names)
      expect(yaml_profile.context_names).to eq(lml.context_names)
    end
  end
end
