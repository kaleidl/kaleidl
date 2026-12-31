# frozen_string_literal: true

require "json"

module Kaleidl
  # The compiled-profile cache form (kaleidl/kaleidl-rs#86): a
  # `kaleidl-profile-compiled/1` JSON envelope beside the instance list
  # in the shared `{name, type, properties}` shape (the same shape the
  # YAML realization carries; references are `{"ref": Name}` mappings).
  #
  # The cache is the loader data without the grammar: a profile compiled
  # by {encode} reloads through {decode} as the identical Profile — the
  # same validation as the YAML realization applies — and labels exactly
  # like the source it was compiled from. The bytes are the core's
  # compiled form: every runtime writes the same envelope for the same
  # profile.
  module CompiledProfile
    SCHEMA = Kaleidl::COMPILED_PROFILE_SCHEMA

    module_function

    # Compiles +profile+ to the envelope JSON string (compact, without a
    # trailing newline — the CLI adds one when printing).
    def encode(profile)
      unless profile.is_a?(Kaleidl::Profile)
        raise Kaleidl::Error,
              "profile_to_compiled requires a Kaleidl::Profile, got #{profile.class}"
      end

      instances = profile.instances.map { |instance| instance_entry(instance) }
      JSON.generate("schema" => SCHEMA, "instances" => instances)
    end

    # Loads a compiled profile (the inverse of {encode}) → a
    # {Kaleidl::Profile}. Refuses bytes that are not a compiled profile,
    # an unknown schema tag, and anything the loaders refuse — duplicate
    # instance names, malformed references, unresolved references.
    def decode(source)
      document = parse_envelope(source)
      verify_schema(document["schema"])
      unless document["instances"].is_a?(Array)
        raise Kaleidl::ParseError,
              "compiled profile parse failed: `instances` must be a sequence"
      end

      Kaleidl::YamlLoader.load_instances(document["instances"])
    end

    # Parses the JSON envelope, refusing anything that is not a JSON
    # object carrying `schema` and `instances`.
    def parse_envelope(source)
      document = JSON.parse(source.to_s)
      unless document.is_a?(Hash)
        raise Kaleidl::ParseError,
              "compiled profile parse failed: the envelope is not a JSON object"
      end
      unless document.key?("schema")
        raise Kaleidl::ParseError,
              "compiled profile parse failed: missing field `schema`"
      end
      unless document.key?("instances")
        raise Kaleidl::ParseError,
              "compiled profile parse failed: missing field `instances`"
      end

      document
    rescue JSON::ParserError, EncodingError => e
      raise Kaleidl::ParseError, "compiled profile parse failed: #{e.message}"
    end

    def verify_schema(schema)
      return if schema == SCHEMA

      raise Kaleidl::ParseError,
            "unsupported compiled profile schema #{schema.inspect} " \
            "(expected #{SCHEMA.inspect})"
    end

    # One instance in the envelope's `{name, type, properties}` shape:
    # the attributes with each reference position (the loader's
    # `reference_paths`) written as a `{"ref": Name}` mapping.
    def instance_entry(instance)
      {
        "name" => instance.name,
        "type" => instance.base,
        "properties" => properties(instance.attributes,
                                   instance.reference_paths, []),
      }
    end

    def properties(value, reference_paths, path)
      case value
      when String
        reference_paths.include?(path.join(".")) ? { "ref" => value } : value
      when Array
        value.each_with_index.map do |item, index|
          properties(item, reference_paths, path + [index])
        end
      when Hash
        value.each_with_object({}) do |(key, nested), out|
          out[key] = properties(nested, reference_paths, path + [key])
        end
      else
        value
      end
    end
  end
end
