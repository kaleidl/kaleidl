# frozen_string_literal: true

require "spec_helper"

# A real channel sink: records every Precono::LogEvent it receives.
class PreconoRecordingHandler
  attr_reader :events

  def initialize
    @events = []
  end

  def handle(event)
    @events << event
  end
end

RSpec.describe "Precono diagnostics and channels (kaleidl/kaleidl#114)" do
  after do
    Kaleidl.channel_handler = nil
  end

  # Ractor#value replaced Ractor#take (Ruby 4.0); the same helper as
  # spec/ractor_spec.rb.
  def ractor_value(ractor)
    ractor.respond_to?(:value) ? ractor.value : ractor.take
  end

  it "declares the kaleidl profile and it validates against the Precono schema" do
    profile = Kaleidl.precono_profile
    expect(Precono.validate_profile(profile)).to eq([])
    expect(profile["schema_version"]).to eq(Precono::SCHEMA_VERSION)
    expect(profile["source"]).to eq("kaleidl")
    expect(profile["codes"].keys).to include("KALEIDL_PARSE_ERROR")
    expect(profile["codes"].keys).to include(
      "KALEIDL_UNREACHABLE_INSTANCE",
      "KALEIDL_CONTEXT_WITHOUT_LABELLER",
      "KALEIDL_LABELLER_WITHOUT_TEMPLATE",
      "KALEIDL_DUPLICATE_LABELLER_ID",
      "KALEIDL_SEQUENCE_SHADOWS_BUILTIN",
      "KALEIDL_MISSING_ELEMENT_ID",
      "KALEIDL_DUPLICATE_ELEMENT_ID",
      "KALEIDL_SELF_TARGET",
      "KALEIDL_DANGLING_TARGET",
    )
    expect(profile["extensions"]["kaleidl.path"]["classification"]).to eq("internal")
    expect(profile["extensions"]["kaleidl.instance"]["classification"]).to eq("public")
    expect(profile["extensions"]["kaleidl.element"]["classification"]).to eq("public")
    expect(Kaleidl.precono_channels.map { |channel| channel["name"] })
      .to include("kaleidl.profile")
    expect(Kaleidl.precono_channels.first["classification"]).to eq("internal")
    expect(Ractor.shareable?(profile)).to be(true)
    expect(Kaleidl.channel_handler).to be_a(Kaleidl::NullHandler)
  end

  it "turns a load failure into a Precono::Diagnostic through the API" do
    error = begin
      Kaleidl.load_lml("NotAnLmlDocument")
      nil
    rescue Kaleidl::ParseError => e
      e
    end
    expect(error).not_to be_nil
    diagnostic = error.diagnostic
    expect(diagnostic).to be_a(Precono::Diagnostic)
    expect(diagnostic.code).to eq("KALEIDL_PARSE_ERROR")
    expect(diagnostic.severity).to eq("error")
    expect(diagnostic.classification).to eq("internal")
    expect(diagnostic.source).to eq("kaleidl")
    expect(diagnostic.message).to eq(error.message)
    expect(Precono.validate("diagnostic", diagnostic.to_h)).to eq([])
    registry = Precono::Registry.new([Kaleidl.precono_profile])
    expect(registry.validate("diagnostic", diagnostic.to_h)).to eq([])
  end

  it "maps each error class to its KALEIDL_ diagnostic code" do
    expect(Kaleidl::ParseError.new("x").diagnostic.code)
      .to eq("KALEIDL_PARSE_ERROR")
    expect(Kaleidl::ResolutionError.new("x").diagnostic.code)
      .to eq("KALEIDL_RESOLUTION_ERROR")
    expect(Kaleidl::SequenceExhaustedError.new("x").diagnostic.code)
      .to eq("KALEIDL_SEQUENCE_EXHAUSTED")
    expect(Kaleidl::Error.new("x").diagnostic.code).to eq("KALEIDL_ERROR")
  end

  it "emits profile-load telemetry on the declared kaleidl.profile channel" do
    handler = PreconoRecordingHandler.new
    Kaleidl.channel_handler = handler
    path = File.expand_path("fixtures/iso_iec_label_style_spec_lml.lml", __dir__)
    Kaleidl.load_profile(path)

    expect(handler.events.length).to eq(1)
    event = handler.events.first
    expect(event).to be_a(Precono::LogEvent)
    expect(event.channel).to eq("kaleidl.profile")
    expect(event.level).to eq("debug")
    expect(event.classification).to eq("internal")
    expect(event.attributes).to eq({ "path" => path })
    expect(Precono.validate("log_event", event.to_h)).to eq([])
    expect(Precono::Registry.new([Kaleidl.precono_profile])
      .validate("log_event", event.to_h)).to eq([])
  end

  it "drops telemetry by default (NullHandler) and filters by the declared level" do
    expect(Kaleidl.log("kaleidl.profile", "debug", "loaded"))
      .to be_a(Precono::LogEvent)
    expect(Kaleidl.log("kaleidl.profile", "trace", "below the declared level"))
      .to be_nil
    expect(Kaleidl.log("other.channel", "debug", "undeclared")).to be_nil
  end

  it "materialises the channel logger per Ractor from the frozen declarations" do
    handler = PreconoRecordingHandler.new
    Kaleidl.channel_handler = handler
    Kaleidl.log("kaleidl.profile", "debug", "main ractor")
    result = ractor_value(Ractor.new do
      [Kaleidl.channel_logger.class.name,
       Kaleidl.channel_handler.class.name,
       Kaleidl.log("kaleidl.profile", "debug", "worker ractor") ? :emitted : :dropped]
    end)
    expect(result).to eq(["Kaleidl::ChannelLogger", "Kaleidl::NullHandler", :emitted])
    expect(handler.events.length).to eq(1)
  end

  describe "profile lint diagnostics" do
    let(:profile) do
      Kaleidl.load_yaml(<<~YAML)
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
        - name: clause_labeller
          type: Labeller
          properties:
            id: clause_labeller
            context: {ref: DocContext}
            type: clause
            sequence: {ref: DecimalNumericSequence}
            template: [ref: ClauseTemplate]
        - name: dead_labeller
          type: Labeller
          properties: { id: dead, context: {ref: DocContext}, type: figure }
        - name: ClauseTemplate
          type: LabelTemplate
          properties: { pattern: "%n" }
      YAML
    end

    it "returns a Precono::Diagnostic per lint finding" do
      findings = Kaleidl.lint(profile)
      diagnostics = Kaleidl.lint_diagnostics(profile)

      expect(findings.map { |finding| finding["code"] })
        .to eq(%w[labeller_without_template unreachable_instance])
      expect(diagnostics.size).to eq(findings.size)
      expect(diagnostics.map(&:code))
        .to eq(%w[KALEIDL_LABELLER_WITHOUT_TEMPLATE KALEIDL_UNREACHABLE_INSTANCE])
      diagnostics.each_with_index do |diagnostic, index|
        expect(diagnostic.severity).to eq(findings[index]["severity"])
        expect(diagnostic.message).to eq(findings[index]["message"])
        expect(diagnostic.classification).to eq("internal")
        expect(diagnostic.metadata).to eq("kaleidl.instance" => "dead_labeller")
        expect(Precono.validate("diagnostic", diagnostic.to_h)).to eq([])
        expect(
          Precono.validate_with_registry(
            "diagnostic", diagnostic.to_h, [Kaleidl.precono_profile]
          ),
        ).to eq([])
      end
    end

    it "fixes an unreachable_instance with a safe deletion at a symbol Location" do
      template, unreachable = Kaleidl.lint_diagnostics(profile)

      expect(template.fix).to be_nil
      expect(unreachable.fix["applicability"]).to eq("safe")
      expect(unreachable.fix["edits"].size).to eq(1)
      edit = unreachable.fix["edits"].first
      expect(edit).not_to have_key("replacement")
      expect(edit["location"]).to eq({ "symbol" => "dead_labeller" })
    end

    it "projects the lint diagnostics to SARIF through Precono.to_sarif" do
      diagnostics = Kaleidl.lint_diagnostics(profile)
      sarif = Precono.to_sarif(diagnostics)
      run = sarif["runs"].first

      expect(sarif["version"]).to eq("2.1.0")
      expect(run["results"].length).to eq(diagnostics.length)
      expect(run["results"].map { |result| result["ruleId"] })
        .to eq(%w[KALEIDL_LABELLER_WITHOUT_TEMPLATE KALEIDL_UNREACHABLE_INSTANCE])
      expect(run["results"].map { |result| result["level"] })
        .to eq(%w[error warning])
      expect(run["tool"]["driver"]["rules"].map { |rule| rule["id"] })
        .to include("KALEIDL_UNREACHABLE_INSTANCE")
    end
  end
end
