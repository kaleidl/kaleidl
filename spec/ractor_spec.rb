# frozen_string_literal: true

require "spec_helper"

# Ractor support follows the Context split: Kaleidl.publish_ractor_state!
# (run by `require "kaleidl"`) publishes the global read-only tier in the
# main Ractor — rhoella's sealed package directories and native core, the
# gem's shareable builtin data and sequence registry caches — and a loaded
# profile is deep-frozen at load, so a hydrated profile is shareable
# read-only as loaded. A run's Result references the host's content tree:
# Result#make_shareable freezes the run's shareable closure (the result,
# its labels, the elements they reference) so the result crosses a Ractor
# boundary read-only.
RSpec.describe "Ractor support" do
  it "publishes the global read-only tier idempotently" do
    expect(Kaleidl.publish_ractor_state!).to be_nil
    expect { Kaleidl.publish_ractor_state! }.not_to raise_error
    expect(Ractor.shareable?(Kaleidl::Builtins.data)).to be(true)
    expect(Ractor.shareable?(Kaleidl::Sequences::Registry.defaults)).to be(true)
    expect(Ractor.shareable?(Kaleidl::Sequences::Registry.lookup("DecimalNumericSequence"))).to be(true)
  end

  it "loads profiles as shareable read-only values from every loader" do
    lml = File.expand_path("fixtures/iso_iec_label_style_spec_lml.lml", __dir__)
    yaml = File.expand_path("fixtures/iso_iec_label_style_spec_yaml.yaml", __dir__)
    loaded = [Kaleidl::ProfileLoader.load_lml(File.read(lml)),
              Kaleidl::ProfileLoader.load_yaml(File.read(yaml)),
              Kaleidl::ProfileLoader.load_file(lml)]

    loaded.each do |candidate|
      expect(candidate.frozen?).to be(true)
      expect(Ractor.shareable?(candidate)).to be(true)
      expect(Ractor.shareable?(candidate.labeller("ClauseLabeller"))).to be(true)
      expect { candidate.labeller("ClauseLabeller").id = "changed" }
        .to raise_error(FrozenError)
    end
  end

  it "hands a loaded profile to a worker with no make_shareable step" do
    expected = label_pairs(profile)

    actual = ractor_value(Ractor.new(profile) do |p|
      tree = Kaleidl::ContentElement.new(
        id: "doc",
        type: "document",
        label_context: "DocumentContext",
        children: (1..5).map { |i| Kaleidl::ContentElement.new(id: "c#{i}", type: "clause") },
      )
      Ractor.make_shareable(
        Kaleidl::Runtime::Engine.new(p).label(tree).labels_by_element_id
          .transform_values { |l| [l.value, l.global_value] },
      )
    end)

    expect(actual).to eq(expected)
  end

  it "makes a run result shareable with Result#make_shareable" do
    tree = Kaleidl::ContentElement.new(
      id: "doc",
      type: "document",
      label_context: "DocumentContext",
      children: [Kaleidl::ContentElement.new(id: "c1", type: "clause")],
    )
    result = Kaleidl::Runtime::Engine.new(profile).label(tree)

    expect(result.frozen?).to be(true)
    expect(Ractor.shareable?(result)).to be(false)
    expect(result.make_shareable).to equal(result)
    expect(Ractor.shareable?(result)).to be(true)
    expect(Ractor.shareable?(result.label_for(tree.children.first))).to be(true)

    value = ractor_value(Ractor.new(result) do |r|
      Ractor.make_shareable(
        r.labels_by_element_id.transform_values { |l| [l.value.dup, l.global_value.dup] },
      )
    end)
    expect(value["c1"]).to eq(["Clause 1", "Clause 1"])
  end

  def ractor_value(ractor)
    ractor.respond_to?(:value) ? ractor.value : ractor.take
  end

  # Worker-side profile loading needs lutaml's Ractor Context fix
  # (lutaml/lutaml#1853): on Ruby 4.1 a worker may not compile model
  # state the main Ractor never published. lutaml 0.12.47 ships the fix
  # as Lutaml::Context.compile_global_state! (the gem's floor); the gate
  # only bites when an older lutaml is resolved.
  def require_lutaml_global_state_fix
    return unless RUBY_VERSION >= "4.1"
    return if Lutaml::Context.respond_to?(:compile_global_state!)

    skip "worker-side profile loading on Ruby 4.1 needs the lutaml global-state fix (lutaml/lutaml#1853)"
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
    require_lutaml_global_state_fix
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
    require_lutaml_global_state_fix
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
