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
    expect(profile["source"]).to eq("kaleidl")
    expect(profile["codes"].keys).to include("KALEIDL_PARSE_ERROR")
    expect(Kaleidl.precono_channels.map { |channel| channel["name"] })
      .to include("kaleidl.profile")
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
end
