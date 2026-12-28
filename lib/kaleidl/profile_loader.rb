# frozen_string_literal: true

module Kaleidl
  # Loads LADL profiles written in the LutaML `.lml` instance syntax
  # (MN 112 worked profile format) into typed Kaleidl profile models.
  #
  # Every instance is hydrated through the lutaml-model framework
  # (Model.from_hash) against the hash mappings declared on the model
  # classes; this class only groups instances by their base class and
  # substitutes labeller template references with the referenced
  # template instances.
  class ProfileLoader
    BUILTIN_SEQUENCE_NAMES = Sequences::Registry.defaults.keys.freeze

    class << self
      def load_lml(text)
        new.load_lml(text)
      end

      def load_lml_with_base(source, base_path)
        new.load_lml_with_base(source, base_path)
      end

      def load_yaml(text)
        new.load_yaml(text)
      end

      def load_file(path)
        new.load_file(path)
      end

      def load_lml_file(path)
        new.load_lml_file(path)
      end

      def load_lml_file_with_imports(path)
        new.load_lml_file_with_imports(path)
      end
    end

    def load_file(path)
      case File.extname(path).downcase
      when ".yaml", ".yml"
        load_yaml(File.read(path, encoding: "UTF-8"))
      else
        load_lml_file(path)
      end
    end

    # Parses an LML profile source string without a base path: an
    # `import` in it is an error (only the file loaders resolve imports
    # — use #load_lml_file or #load_lml_with_base).
    def load_lml(text)
      document = Lml::Parser.parse(text)
      Lml::Loader.check_import_paths(document.imports)
      unless document.imports.empty?
        raise Kaleidl::ParseError,
          "LML import #{document.imports.first.inspect} requires a base " \
          "path: load the profile from a file (load_lml_file) or pass " \
          "its directory (load_lml_with_base)"
      end
      if (decl = document.instances.find(&:override?))
        raise Kaleidl::ParseError,
          "override of instance #{decl.name.inspect}: no imported base " \
          "instance to replace"
      end

      finish_instances(document.instances)
    end

    # Parses an LML profile file, resolving its `import "path"` directives
    # relative to the importing file's directory (kaleidl/kaleidl-rs#87).
    def load_lml_file(path)
      load_lml_file_with_imports(path).first
    end

    # #load_lml_file and the files it composed, in composition order
    # (imported files before the importing file; the root file last).
    def load_lml_file_with_imports(path)
      loader = Lml::Loader.new
      loader.load_file(path)
      [finish_instances(loader.instances), loader.composed]
    end

    # Parses LML source with a base directory its `import` paths resolve
    # from — the string API's form of #load_lml_file.
    def load_lml_with_base(source, base_path)
      loader = Lml::Loader.new
      loader.load_source(source, base_path)
      finish_instances(loader.instances)
    end

    def load_yaml(text)
      require_relative "yaml_loader"
      YamlLoader.load(text)
    end

    # Shared pipeline for the realizations: index the parsed instances,
    # verify references resolve, and build the Profile.
    def load_instances(instances, declared_names:)
      check_duplicate_names(instances)
      check_references(instances, declared_names)
      build_profile(instances)
    end

    private

    # Validation shared by the loaded (composed) instance lists: unique
    # names and hydration into the typed profile models.
    def finish_instances(instances)
      check_duplicate_names(instances)
      build_profile(instances)
    end

    def check_duplicate_names(instances)
      names = instances.map(&:name)
      repeated = names.tally.select { |_, count| count > 1 }
      raise Kaleidl::ParseError,
        "duplicate instance name in profile: #{repeated.keys.join(", ")}" unless repeated.empty?
    end

    # MN 112 "Label style realizations": a reference resolves to a
    # declared instance or a built-in sequence. Refs are recorded at
    # parse/conversion time — a bare LML identifier and a YAML
    # `{ref:}` mapping are references; quoted strings never are.
    def check_references(instances, declared_names)
      instances.each do |instance|
        instance.references.each do |ref|
          next if declared_names.include?(ref)

          raise Kaleidl::ResolutionError,
            "instance #{instance.name.inspect} references undefined " \
            "instance #{ref.inspect}"
        end
      end
    end

    def build_profile(instances)
      @index = {}
      instances.each { |instance| @index[instance.name] = instance }
      built = {}
      @index.each do |name, instance|
        built[name] = hydrate(name, instance)
      end
      style = built.values.find { |m| m.is_a?(Kaleidl::LabelStyle) }
      raise Kaleidl::ParseError, "profile defines no LabelStyle instance" unless style

      # Loaded data is read-only global content: deep-frozen, so the
      # profile is Ractor-shareable as loaded (no make_shareable step).
      Ractor.make_shareable(Profile.new(
        style: style,
        labellers: select_models(built, Kaleidl::Labeller),
        contexts: select_models(built, Kaleidl::LabelContext),
        templates: select_models(built, Kaleidl::LabelTemplate),
        sequences: select_models(built, Kaleidl::NumericSequence, Kaleidl::CharacterSequence),
        elements: select_models(built, Kaleidl::ContentElement),
        labels: select_models(built, Kaleidl::Label),
        lml_instances: instances,
      ))
    end

    def select_models(built, *types)
      built.select { |_, model| types.any? { |t| model.is_a?(t) } }
    end

    def hydrate(name, instance)
      klass = class_for_base(name, instance)
      attrs = prepared_attributes(name, instance)
      klass.from_hash(attrs)
    end

    def class_for_base(name, instance)
      unless instance.base
        raise Kaleidl::ParseError,
          "instance #{name.inspect} declares no base class"
      end
      unless Kaleidl::Builtins.profile_instance_types.include?(instance.base)
        raise Kaleidl::ParseError,
          "instance #{name.inspect} extends unknown base class " \
          "#{instance.base.inspect}"
      end
      Kaleidl.const_get(instance.base, false)
    end

    # Labeller template references are substituted with the referenced
    # template instances' attribute hashes so that from_hash hydrates
    # nested Kaleidl::LabelTemplate objects (MN 112 labeller/template
    # references are by instance name).
    def prepared_attributes(_name, instance)
      attrs = instance.attributes.dup
      substitute_template_ref(attrs, "template")
      substitute_template_ref(attrs, "global_template")
      attrs
    end

    def substitute_template_ref(attrs, key)
      return unless attrs.key?(key)

      value = attrs[key]
      attrs[key] = resolve_template_list(value)
    end

    def resolve_template_list(value)
      refs = value.is_a?(Array) ? value : [value]
      refs.map do |ref|
        case ref
        when String
          template_instance = @index[ref]
          unless template_instance
            raise Kaleidl::ResolutionError,
              "labeller references undefined template instance #{ref.inspect}"
          end
          template_instance.attributes.dup
        when Hash
          ref.dup
        else
          raise Kaleidl::ParseError,
            "invalid template reference: #{ref.inspect}"
        end
      end
    end
  end
end
