# frozen_string_literal: true

require "set"
require "yaml"

module Kaleidl
  # Loads LADL profiles written in the YAML realization (MN 112 "Label
  # style realizations"): a single document with `schema: mn112/1` and a
  # sequence of `instances`, each carrying exactly `name`, `type` and
  # `properties`; references are `{ref: Name}` mappings.
  #
  # Validation follows the specification's rejection list: aliases and
  # custom tags are refused, repeated mapping keys are refused, the
  # schema value must be `mn112/1`, instance names must be unique, a
  # `ref` mapping carries no other key and a string value, and every
  # reference resolves to a declared instance or a built-in sequence.
  class YamlLoader
    SCHEMA = Kaleidl::Builtins.profile_schema

    class << self
      def load(text)
        new.load(text)
      end

      # Builds a profile from an `instances` sequence in the shared
      # `{name, type, properties}` shape — the YAML realization's
      # `instances` and the compiled-profile envelope's `instances`
      # (kaleidl/kaleidl-rs#86). The same validation as {load} applies:
      # unique names, known models and references that resolve to a
      # declared instance or a built-in sequence.
      def load_instances(raw_instances)
        new.load_instances(raw_instances)
      end
    end

    def load(text)
      document = parse_document(text)
      load_instances(document["instances"])
    end

    # Builds a profile from the instance mappings (the shared loader
    # path of the YAML realization and the compiled-profile cache).
    def load_instances(raw_instances)
      raise Kaleidl::ParseError, "`instances` must be a sequence" unless raw_instances.is_a?(Array)

      instances = raw_instances.map { |raw| build_instance(raw) }
      ProfileLoader.new.load_instances(instances,
                                       declared_names: declared_names(instances))
    end

    private

    def parse_document(text)
      document = safe_yaml(text)
      unless document.is_a?(Hash) && document.keys.sort == %w[instances schema]
        raise Kaleidl::ParseError,
              "a YAML realization is a mapping with exactly the keys " \
              "`schema` and `instances`"
      end
      unless document["schema"] == SCHEMA
        raise Kaleidl::ParseError,
              "unsupported schema #{document["schema"].inspect}; expected #{SCHEMA.inspect}"
      end

      document
    end

    # Psych with aliases disabled refuses anchors/aliases; custom tags
    # raise on safe_load. Repeated mapping keys are refused by walking
    # the node tree, which Psych's scalar loaders otherwise tolerate.
    def safe_yaml(text)
      tree = Psych.parse(text)
      check_node(tree)
      YAML.safe_load(text, aliases: false)
    rescue Psych::Exception => e
      raise Kaleidl::ParseError, "invalid YAML realization: #{e.message}"
    end

    def check_node(node)
      case node
      when Psych::Nodes::Alias
        raise Kaleidl::ParseError, "aliases are not allowed in a realization"
      when Psych::Nodes::Mapping
        keys = node.children.each_slice(2).map(&:first)
        names = keys.map do |key|
          unless key.is_a?(Psych::Nodes::Scalar) && !key.tag
            raise Kaleidl::ParseError,
                  "mapping keys must be plain scalars"
          end

          key.value
        end
        repeated = names.tally.select { |_, count| count > 1 }
        unless repeated.empty?
          raise Kaleidl::ParseError,
                "repeated mapping keys: #{repeated.keys.join(", ")}"
        end

        node.children.each { |child| check_node(child) }
      when Psych::Nodes::Sequence, Psych::Nodes::Stream
        node.children.each { |child| check_node(child) }
      when Psych::Nodes::Scalar
        if node.tag
          raise Kaleidl::ParseError,
                "custom tags are not allowed in a realization"
        end
      when Psych::Nodes::Document
        check_node(node.root)
      end
    end

    def build_instance(raw)
      unless raw.is_a?(Hash) && raw.keys.sort == %w[name properties type]
        raise Kaleidl::ParseError,
              "each instance mapping has exactly the keys `name`, `type` " \
              "and `properties`"
      end
      name = raw["name"]
      type = raw["type"]
      properties = raw["properties"] || {}
      raise Kaleidl::ParseError, "instance name must be a non-empty string" unless name.is_a?(String) && !name.empty?
      unless Kaleidl::Builtins.profile_instance_types.include?(type)
        raise Kaleidl::ParseError,
              "instance #{name.inspect} realizes unknown model #{type.inspect}"
      end
      unless properties.is_a?(Hash)
        raise Kaleidl::ParseError,
              "instance #{name.inspect} properties must be a mapping"
      end

      @current_refs = []
      @current_ref_paths = []
      Lml::Instance.new(
        name: name,
        base: type,
        attributes: convert_properties(properties, name),
        references: @current_refs.uniq,
        reference_paths: @current_ref_paths.uniq,
      )
    end

    # `{ref: Name}` mappings become the referenced name, the same
    # representation the LML realization yields for a bare reference,
    # and are recorded for the loader's resolution check.
    def convert_properties(value, instance_name, path = [])
      case value
      when Hash
        if value.key?("ref")
          unless value.keys == ["ref"]
            raise Kaleidl::ParseError,
                  "instance #{instance_name.inspect} has a ref mapping with " \
                  "keys other than `ref`"
          end
          ref = value["ref"]
          unless ref.is_a?(String) && !ref.empty?
            raise Kaleidl::ParseError,
                  "instance #{instance_name.inspect} has a ref mapping whose " \
                  "value is not a string"
          end
          @current_refs << ref
          @current_ref_paths << path.join(".")
          ref
        else
          value.each_with_object({}) do |(key, nested), out|
            out[key] = convert_properties(nested, instance_name, path + [key])
          end
        end
      when Array
        value.each_with_index.map do |nested, index|
          convert_properties(nested, instance_name, path + [index])
        end
      else
        value
      end
    end

    def declared_names(instances)
      (ProfileLoader::BUILTIN_SEQUENCE_NAMES + instances.map(&:name)).to_set
    end
  end
end
