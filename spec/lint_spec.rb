# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Profile lint (kaleidl/kaleidl-rs#101)" do
  let(:smelly_yaml) do
    <<~YAML
      schema: mn112/1
      instances:
      - name: Style
        type: LabelStyle
        properties:
          name: "Lint style"
          contexts: [ref: DocContext]
          labellers: ["id:clause_labeller"]
      - name: DocContext
        type: LabelContext
        properties: { name: doc }
      - name: EmptyContext
        type: LabelContext
        properties: { name: empty }
      - name: clause_labeller
        type: Labeller
        properties:
          id: clause_labeller
          context: {ref: DocContext}
          type: clause
          sequence: {ref: DecimalNumericSequence}
          template: [ref: ClauseTemplate]
      - name: other_labeller
        type: Labeller
        properties:
          id: clause_labeller
          context: {ref: DocContext}
          type: subclause
          sequence: {ref: DecimalNumericSequence}
          template: [ref: ClauseTemplate]
      - name: dead_labeller
        type: Labeller
        properties: { id: dead, context: {ref: DocContext}, type: figure }
      - name: ClauseTemplate
        type: LabelTemplate
        properties: { pattern: "%n" }
      - name: DecimalNumericSequence
        type: NumericSequence
        properties: { format: decimal }
    YAML
  end

  let(:smelly) { Kaleidl.load_yaml(smelly_yaml) }

  def codes_for(findings, instance)
    findings
      .select { |finding| finding["instance"] == instance }
      .map { |finding| finding["code"] }
  end

  it "lints every fixture profile without an error finding" do
    paths = Dir[File.expand_path("fixtures/*.{lml,yaml}", __dir__)]
    expect(paths).not_to be_empty
    paths.each do |path|
      findings = Kaleidl.lint(Kaleidl.load_profile(path))
      expect(findings.select { |finding| finding["severity"] == "error" })
        .to eq([]), "#{path}: #{findings.inspect}"
    end
  end

  it "reports a clean profile as no findings" do
    path = File.expand_path("fixtures/iso_iec_label_style.lml", __dir__)
    expect(Kaleidl.lint(Kaleidl.load_profile(path))).to eq([])
  end

  it "names each finding's instance and sorts errors first" do
    findings = Kaleidl.lint(smelly)

    expect(findings.first["severity"]).to eq("error")
    expect(codes_for(findings, "dead_labeller"))
      .to eq(%w[labeller_without_template unreachable_instance])
    expect(codes_for(findings, "EmptyContext"))
      .to eq(%w[context_without_labeller unreachable_instance])
    # The style's `id:clause_labeller` reaches the first labeller with
    # that id; the duplicate is both ambiguous and unreachable.
    expect(codes_for(findings, "other_labeller"))
      .to eq(%w[duplicate_labeller_id unreachable_instance])
    expect(codes_for(findings, "DecimalNumericSequence"))
      .to eq(["sequence_shadows_builtin"])
    expect(codes_for(findings, "clause_labeller")).to be_empty
    expect(codes_for(findings, "ClauseTemplate")).to be_empty
  end

  it "matches the core's messages for all five checks" do
    findings = Kaleidl.lint(smelly)
    by_key = findings.to_h do |finding|
      [[finding["code"], finding["instance"]], finding]
    end

    expect(by_key.fetch(%w[labeller_without_template dead_labeller])).to eq(
      "code" => "labeller_without_template",
      "severity" => "error",
      "instance" => "dead_labeller",
      "message" => 'labeller "dead_labeller" has no label template — ' \
                   "labeling an element it labels fails",
    )
    expect(by_key.fetch(%w[unreachable_instance dead_labeller])).to eq(
      "code" => "unreachable_instance",
      "severity" => "warning",
      "instance" => "dead_labeller",
      "message" => 'Labeller "dead_labeller" is not reachable from the style — ' \
                   "no context, labeller or template references it",
    )
    expect(by_key.fetch(%w[context_without_labeller EmptyContext])).to eq(
      "code" => "context_without_labeller",
      "severity" => "warning",
      "instance" => "EmptyContext",
      "message" => 'label context "EmptyContext" has no labeller bound to it — ' \
                   "an element declaring it takes the nearest ancestor's label",
    )
    expect(by_key.fetch(%w[duplicate_labeller_id other_labeller])).to eq(
      "code" => "duplicate_labeller_id",
      "severity" => "warning",
      "instance" => "other_labeller",
      "message" => 'labeller id "clause_labeller" is also declared by ' \
                   '"clause_labeller" — a label\'s labeller_id does not say ' \
                   "which labeller assigned it",
    )
    expect(by_key.fetch(%w[sequence_shadows_builtin DecimalNumericSequence])).to eq(
      "code" => "sequence_shadows_builtin",
      "severity" => "warning",
      "instance" => "DecimalNumericSequence",
      "message" => 'sequence "DecimalNumericSequence" shadows the built-in ' \
                   "sequence of the same name",
    )
  end

  it "orders findings by severity, then instance, then check code" do
    findings = Kaleidl.lint(smelly)
    expect(findings.map { |finding| [finding["severity"], finding["instance"], finding["code"]] })
      .to eq([
               %w[error dead_labeller labeller_without_template],
               %w[warning DecimalNumericSequence sequence_shadows_builtin],
               %w[warning EmptyContext context_without_labeller],
               %w[warning EmptyContext unreachable_instance],
               %w[warning dead_labeller unreachable_instance],
               %w[warning other_labeller duplicate_labeller_id],
               %w[warning other_labeller unreachable_instance],
             ])
  end

  it "reports nothing as dead for a profile without a style" do
    profile = Kaleidl::Profile.new(
      style: nil,
      lml_instances: [
        Kaleidl::Lml::Instance.new(
          name: "DocContext", base: "LabelContext", attributes: { "name" => "doc" },
        ),
      ],
    )
    findings = Kaleidl.lint(profile)
    expect(findings.map { |finding| finding["code"] })
      .not_to include("unreachable_instance")
    expect(findings.map { |finding| finding["code"] })
      .to eq(["context_without_labeller"])
  end

  it "lints the LML and YAML realizations of a profile identically" do
    lml = File.expand_path("fixtures/iso_iec_label_style_spec_lml.lml", __dir__)
    yaml = File.expand_path("fixtures/iso_iec_label_style_spec_yaml.yaml", __dir__)
    expect(Kaleidl.lint(Kaleidl.load_profile(lml)))
      .to eq(Kaleidl.lint(Kaleidl.load_profile(yaml)))
  end

  it "is the Profile#lint method" do
    expect(smelly.lint).to eq(Kaleidl.lint(smelly))
  end
end
