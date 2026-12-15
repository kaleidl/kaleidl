# frozen_string_literal: true

require "spec_helper"
require "lutaml/lml"
require "lutaml/lml/format" # lutaml/lml alone leaves the :lml format registration behind the Lutaml::Lml::Format autoload
require "lutaml/model/version"

# lutaml 0.12.9+ materializes attribute defaults the LML source does not
# carry (`char_direction = ltr` grows on every round-trip; bisected:
# 0.12.5-0.12.8 stable, 0.12.9/0.12.10 unstable). Filed upstream at
# lutaml/lutaml#1638 — tracked for the gem in kaleidl#55. Run the suite
# against a fixed lutaml; the gate keeps main green until then.
LUTAML_ROUNDTRIP_BROKEN =
  Gem::Version.new(Lutaml::Model::VERSION) >= Gem::Version.new("0.12.9")

# MN 112 "Label style realizations", testsuite issue #32.1: the model is
# the authority — model → canonical realization text → model must derive
# the same instance and stable bytes, whatever realization the profile
# was loaded from.
RSpec.describe "realization round-trip" do
  let(:profiles) do
    [
      Kaleidl::ProfileLoader.load_file(LADL_MN112A_PROFILE),
      Kaleidl::ProfileLoader.load_file(
        File.expand_path("fixtures/iso_iec_label_style_spec_lml.lml", __dir__),
      ),
      Kaleidl::ProfileLoader.load_file(
        File.expand_path("fixtures/iso_iec_label_style_spec_yaml.yaml", __dir__),
      ),
    ]
  end

  def instance_set(profile)
    list = { "style" => profile.style }
    profile.labeller_names.sort.each { |name| list["labeller:#{name}"] = profile.labeller(name) }
    profile.context_names.sort.each { |name| list["context:#{name}"] = profile.context(name) }
    profile.template_names.sort.each { |name| list["template:#{name}"] = profile.template(name) }
    profile.sequence_names.sort.each { |name| list["sequence:#{name}"] = profile.sequence(name) }
    list.to_a
  end

  def instances
    profiles.flat_map { |profile| instance_set(profile) }
  end

  describe "the :lml realization" do
    it "round-trips every labeller byte-stably",
       if: !LUTAML_ROUNDTRIP_BROKEN do
      instances.each do |label, model|
        next unless model.is_a?(Kaleidl::Labeller)

        text = model.to_lml
        from = Kaleidl::Labeller.from_lml(text)
        expect(from).to eq(model), label
        expect(from.to_lml).to eq(text), label
      end
    end

    it "round-trips every context byte-stably",
       if: !LUTAML_ROUNDTRIP_BROKEN do
      instances.each do |label, model|
        next unless model.is_a?(Kaleidl::LabelContext)

        text = model.to_lml
        from = Kaleidl::LabelContext.from_lml(text)
        expect(from).to eq(model), label
        expect(from.to_lml).to eq(text), label
      end
    end

    it "round-trips every template byte-stably",
       if: !LUTAML_ROUNDTRIP_BROKEN do
      instances.each do |label, model|
        next unless model.is_a?(Kaleidl::LabelTemplate)

        text = model.to_lml
        from = Kaleidl::LabelTemplate.from_lml(text)
        expect(from).to eq(model), label
        expect(from.to_lml).to eq(text), label
      end
    end

    it "round-trips the style instance",
       if: !LUTAML_ROUNDTRIP_BROKEN do
      text = profiles.first.style.to_lml
      from = Kaleidl::LabelStyle.from_lml(text)
      expect(from).to eq(profiles.first.style), "style"
      expect(from.to_lml).to eq(text), "style"
    end

    it "declares no sequence instances" do
      profiles.each do |profile|
        expect(profile.sequence_names).to be_empty
      end
    end
  end

  describe "the runtime default sequences" do
    it "round-trip through :lml and :yaml",
       if: !LUTAML_ROUNDTRIP_BROKEN do
      Kaleidl::Sequences::Registry.defaults.each do |name, model|
        expect(model.class.from_lml(model.to_lml)).to eq(model), name
        expect(model.class.from_yaml(model.to_yaml)).to eq(model), name
      end
    end

    it "are byte-stable through :lml",
       if: !LUTAML_ROUNDTRIP_BROKEN do
      Kaleidl::Sequences::Registry.defaults.each do |name, model|
        text = model.to_lml
        expect(model.class.from_lml(text).to_lml).to eq(text), name
      end
    end
  end

  describe "the :yaml realization" do
    it "round-trips every profile instance, including the style" do
      instances.each do |label, model|
        expect(model.class.from_yaml(model.to_yaml)).to eq(model), label
      end
    end
  end
end
