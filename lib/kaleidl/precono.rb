# frozen_string_literal: true

module Kaleidl
  # The classification label the kaleidl library's diagnostics and channel
  # events carry (Precono schema 0.3.0): profile analysis output names
  # instances of the profile under inspection and may carry host-local
  # profile paths, so it is internal — not for redistribution by default.
  PRECONO_CLASSIFICATION = "internal"

  # The profile lint check code to the kaleidl profile diagnostic code.
  LINT_CODES = {
    "unreachable_instance" => "KALEIDL_UNREACHABLE_INSTANCE",
    "context_without_labeller" => "KALEIDL_CONTEXT_WITHOUT_LABELLER",
    "labeller_without_template" => "KALEIDL_LABELLER_WITHOUT_TEMPLATE",
    "duplicate_labeller_id" => "KALEIDL_DUPLICATE_LABELLER_ID",
    "sequence_shadows_builtin" => "KALEIDL_SEQUENCE_SHADOWS_BUILTIN",
  }.freeze

  # The document lint check code to the kaleidl profile diagnostic code
  # (kaleidl/kaleidl-rs#136).
  DOCUMENT_LINT_CODES = {
    "missing_element_id" => "KALEIDL_MISSING_ELEMENT_ID",
    "duplicate_element_id" => "KALEIDL_DUPLICATE_ELEMENT_ID",
    "self_target" => "KALEIDL_SELF_TARGET",
    "dangling_target" => "KALEIDL_DANGLING_TARGET",
  }.freeze

  # The kaleidl library's Precono profile fragment (Precono schema 0.3.0,
  # kaleidl/kaleidl#114): the `kaleidl` source, its diagnostic-code
  # dictionary, its extension declarations, and its declared channels.
  # Validated by `Precono.validate_profile`; hosts aggregate it into a
  # `Precono::Registry`.
  PRECONO_PROFILE = Ractor.make_shareable(
    {
      "profile" => "kaleidl",
      "profile_version" => "0.1.0",
      "schema_version" => "0.3.0",
      "source" => "kaleidl",
      "description" =>
        "Kaleidl — the MN 112 (LADL) labeling engine: profile loading " \
        "and label assignment.",
      "codes" => {
        "KALEIDL_ERROR" => {
          "source" => "kaleidl",
          "default_severity" => "error",
          "summary" => "A Kaleidl failure that is not otherwise classified.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_PARSE_ERROR" => {
          "source" => "kaleidl",
          "default_severity" => "error",
          "summary" => "A profile document could not be parsed.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_RESOLUTION_ERROR" => {
          "source" => "kaleidl",
          "default_severity" => "error",
          "summary" => "A profile references an instance that is not declared.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_SEQUENCE_EXHAUSTED" => {
          "source" => "kaleidl",
          "default_severity" => "error",
          "summary" => "A sequence cannot produce the requested position.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_UNREACHABLE_INSTANCE" => {
          "source" => "kaleidl",
          "default_severity" => "warning",
          "summary" => "A profile instance is not reachable from the label style.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_CONTEXT_WITHOUT_LABELLER" => {
          "source" => "kaleidl",
          "default_severity" => "warning",
          "summary" => "A label context has no labeller.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_LABELLER_WITHOUT_TEMPLATE" => {
          "source" => "kaleidl",
          "default_severity" => "warning",
          "summary" => "A labeller has no label template.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_DUPLICATE_LABELLER_ID" => {
          "source" => "kaleidl",
          "default_severity" => "warning",
          "summary" => "More than one labeller shares the same model id.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_SEQUENCE_SHADOWS_BUILTIN" => {
          "source" => "kaleidl",
          "default_severity" => "warning",
          "summary" => "A profile sequence shadows a built-in MN 112 sequence.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_MISSING_ELEMENT_ID" => {
          "source" => "kaleidl",
          "default_severity" => "warning",
          "summary" => "A content element has no id.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_DUPLICATE_ELEMENT_ID" => {
          "source" => "kaleidl",
          "default_severity" => "error",
          "summary" => "More than one content element uses the same id.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_SELF_TARGET" => {
          "source" => "kaleidl",
          "default_severity" => "error",
          "summary" => "A content element targets itself.",
          "doc_url" => "https://www.kaleidl.org/",
        },
        "KALEIDL_DANGLING_TARGET" => {
          "source" => "kaleidl",
          "default_severity" => "error",
          "summary" =>
            "A content element targets an id no element in the document has.",
          "doc_url" => "https://www.kaleidl.org/",
        },
      },
      "extensions" => {
        "kaleidl.instance" => {
          "type" => "string",
          "description" =>
            "Profile instance name involved in the diagnostic, e.g. a " \
            "lint finding's instance.",
          "applies_to" => %w[Diagnostic],
          "classification" => "public",
        },
        "kaleidl.element" => {
          "type" => "string",
          "description" =>
            "Content element id involved in the diagnostic, e.g. a " \
            "document lint finding's element or a label error's element.",
          "applies_to" => %w[Diagnostic],
          "classification" => "public",
        },
        "kaleidl.path" => {
          "type" => "string",
          "description" => "Profile file path involved in the diagnostic or event.",
          "applies_to" => %w[Diagnostic LogEvent],
          "classification" => "internal",
        },
      },
      "channels" => [
        {
          "name" => "kaleidl.profile",
          "level" => "debug",
          "source" => "kaleidl",
          "description" => "Profile loading and validation telemetry.",
          "classification" => "internal",
        },
      ],
    },
  )

  PRECONO_CHANNELS = PRECONO_PROFILE["channels"]

  # The default channel handler: drops every event. The library prints
  # nothing unless a host installs a handler through
  # `Kaleidl.channel_handler=`.
  class NullHandler
    def handle(_event); end

    INSTANCE = new.freeze
  end

  # The per-Ractor channel emitter: reads the declared channels
  # (PRECONO_CHANNELS), drops an event below its channel's declared level
  # and emits `Precono::LogEvent` values to the handler. A logger is never
  # shared across Ractors — each Ractor materialises its own from the
  # frozen declarations (`Kaleidl.channel_logger`).
  class ChannelLogger
    LEVELS = Precono::LEVELS

    def initialize(channels, handler)
      @levels = channels.to_h do |channel|
        [channel["name"], LEVELS.index(channel["level"])]
      end
      @classifications = channels.to_h do |channel|
        [channel["name"], channel["classification"]]
      end
      @handler = handler
    end

    # Emits `level` on a declared channel; returns the Precono::LogEvent,
    # or nil when the channel is not declared or the level is below the
    # channel's declared minimum. The event carries the channel's declared
    # classification.
    def emit(channel, level, message = nil, attributes: nil)
      minimum = @levels[channel]
      index = LEVELS.index(level)
      return nil if minimum.nil? || index.nil? || index < minimum

      event = Precono::LogEvent.new(
        timestamp: Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
        channel: channel,
        level: level,
        message: message,
        attributes: attributes,
        classification: @classifications[channel],
      )
      @handler.handle(event)
      event
    end
  end
end
