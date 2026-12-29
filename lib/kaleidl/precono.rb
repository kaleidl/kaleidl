# frozen_string_literal: true

module Kaleidl
  # The kaleidl library's Precono profile fragment (Precono schema 0.1.0,
  # kaleidl/kaleidl#114): the `kaleidl` source, its diagnostic-code
  # dictionary and its declared channels. Validated by
  # `Precono.validate_profile`; hosts aggregate it into a
  # `Precono::Registry`.
  PRECONO_PROFILE = Ractor.make_shareable(
    {
      "profile" => "kaleidl",
      "profile_version" => "0.1.0",
      "schema_version" => "0.1.0",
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
      },
      "channels" => [
        {
          "name" => "kaleidl.profile",
          "level" => "debug",
          "source" => "kaleidl",
          "description" => "Profile loading and validation telemetry.",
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
      @handler = handler
    end

    # Emits `level` on a declared channel; returns the Precono::LogEvent,
    # or nil when the channel is not declared or the level is below the
    # channel's declared minimum.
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
      )
      @handler.handle(event)
      event
    end
  end
end
