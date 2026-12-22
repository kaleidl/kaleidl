# frozen_string_literal: true

require "spec_helper"

# Ractor support: `require "kaleidl"` publishes rhoella's sealed package
# directories and seeds its native core in the main Ractor
# (Rhoella.publish_ractor_state!), and the gem's own builtin data and
# sequence registry caches are shareable — a profile hydrated in the main
# Ractor and made shareable labels a tree, including CLDR plural
# templating through rhoella, inside non-main Ractors.
RSpec.describe "Ractor support" do
  def ractor_value(ractor)
    ractor.respond_to?(:value) ? ractor.value : ractor.take
  end

  def label_pairs(profile, catalog: nil)
    tree = Kaleidl::ContentElement.new(
      id: "doc",
      type: "document",
      label_context: "DocumentContext",
      children: (1..5).map { |i| Kaleidl::ContentElement.new(id: "c#{i}", type: "clause") },
    )
    engine = if catalog
               Kaleidl::Runtime::Engine.new(profile, labels: catalog)
             else
               Kaleidl::Runtime::Engine.new(profile)
             end
    result = engine.label(tree).labels_by_element_id
    result.to_h { |id, label| [id, [label.value, label.global_value]] }
  end

  let(:profile) { Kaleidl::ProfileLoader.load_lml(File.read(LADL_MN112A_PROFILE)) }

  before do
    skip "Ractor is not available on this Ruby" unless defined?(Ractor)
  end

  it "labels a tree inside a non-main Ractor from a shared profile" do
    shared = Ractor.make_shareable(profile)
    expected = label_pairs(profile)

    actual = ractor_value(Ractor.new(shared) do |p|
      children = (1..5).map { |i| Kaleidl::ContentElement.new(id: "c#{i}", type: "clause") }
      tree = Kaleidl::ContentElement.new(
        id: "doc",
        type: "document",
        label_context: "DocumentContext",
        children: children,
      )
      result = Kaleidl::Runtime::Engine.new(p).label(tree).labels_by_element_id
      Ractor.make_shareable(result.to_h { |id, label| [id, [label.value, label.global_value]] })
    end)

    expect(actual).to eq(expected)
  end

  it "renders CLDR plural labels inside a non-main Ractor" do
    catalog = {
      "_locale" => "ru",
      "clause" => "{ $n -> [one] { $n } пункт [few] { $n } пункта *[many] { $n } пунктов }",
    }
    shared_profile = Ractor.make_shareable(profile)
    shared_catalog = Ractor.make_shareable(catalog)
    expected = label_pairs(profile, catalog: catalog)["c5"]

    actual = ractor_value(Ractor.new(shared_profile, shared_catalog) do |p, c|
      children = (1..5).map { |i| Kaleidl::ContentElement.new(id: "c#{i}", type: "clause") }
      tree = Kaleidl::ContentElement.new(
        id: "doc",
        type: "document",
        label_context: "DocumentContext",
        children: children,
      )
      label = Kaleidl::Runtime::Engine.new(p, labels: c).label(tree).labels_by_element_id["c5"]
      [label.value.dup.freeze, label.global_value.dup.freeze]
    end)

    expect(actual).to eq(expected)
  end

  it "runs sequential worker Ractors" do
    shared = Ractor.make_shareable(profile)
    values = Array.new(2) do
      ractor_value(Ractor.new(shared) do |p|
        tree = Kaleidl::ContentElement.new(
          id: "doc",
          type: "document",
          label_context: "DocumentContext",
          children: [Kaleidl::ContentElement.new(id: "c1", type: "clause")],
        )
        Kaleidl::Runtime::Engine.new(p).label(tree).labels_by_element_id["c1"].value.dup.freeze
      end)
    end

    expect(values).to eq(["Clause 1", "Clause 1"])
  end

  it "loads an LML profile inside a non-main Ractor and labels identically" do
    source = File.read(File.expand_path("fixtures/iso_iec_label_style_spec_lml.lml", __dir__)).freeze
    expected = label_pairs(Kaleidl::ProfileLoader.load_lml(source))

    actual = ractor_value(Ractor.new(source) do |s|
      children = (1..5).map { |i| Kaleidl::ContentElement.new(id: "c#{i}", type: "clause") }
      tree = Kaleidl::ContentElement.new(
        id: "doc",
        type: "document",
        label_context: "DocumentContext",
        children: children,
      )
      result = Kaleidl::Runtime::Engine.new(Kaleidl::ProfileLoader.load_lml(s)).label(tree)
      Ractor.make_shareable(
        result.labels_by_element_id.transform_values { |l| [l.value, l.global_value] },
      )
    end)

    expect(actual).to eq(expected)
  end

  it "loads a YAML profile inside a non-main Ractor and labels identically" do
    source = File.read(File.expand_path("fixtures/iso_iec_label_style_spec_yaml.yaml", __dir__)).freeze
    expected = label_pairs(Kaleidl::ProfileLoader.load_yaml(source))

    actual = ractor_value(Ractor.new(source) do |s|
      children = (1..5).map { |i| Kaleidl::ContentElement.new(id: "c#{i}", type: "clause") }
      tree = Kaleidl::ContentElement.new(
        id: "doc",
        type: "document",
        label_context: "DocumentContext",
        children: children,
      )
      result = Kaleidl::Runtime::Engine.new(Kaleidl::ProfileLoader.load_yaml(s)).label(tree)
      Ractor.make_shareable(
        result.labels_by_element_id.transform_values { |l| [l.value, l.global_value] },
      )
    end)

    expect(actual).to eq(expected)
  end
end
