# frozen_string_literal: true

module Kaleidl
  # A loaded LADL profile: the LabelStyle model described by the profile
  # document, together with the instance tables of its labellers,
  # contexts, templates, sequences, content elements and labels, keyed by
  # instance name.
  class Profile
    attr_reader :style

    # The profile's instances in declaration order: the parsed
    # name/type/attributes records the loaders built the profile from —
    # what the profile lint ({Kaleidl.lint}) inspects.
    attr_reader :instances

    def initialize(style:, labellers: {}, contexts: {}, templates: {},
      sequences: {}, elements: {}, labels: {}, lml_instances: [])
      @style = style
      @labellers = labellers
      @contexts = contexts
      @templates = templates
      @sequences = sequences
      @elements = elements
      @labels = labels
      @lml_instances = lml_instances.dup.freeze
      @instances = @lml_instances
    end

    # The profile as an LML document (the canonical
    # `instance Name < Type { ... }` form). The output parses back to
    # the same instance data: `Kaleidl::ProfileLoader.load_lml(to_lml)`
    # hydrates the same models.
    def to_lml
      if @lml_instances.empty?
        raise Kaleidl::Error,
          "profile has no parsed LML instances to serialize"
      end

      Lml::Writer.write(@lml_instances)
    end

    # The compiled-profile form (kaleidl/kaleidl-rs#86): the cache
    # {Kaleidl.load_profile_compiled} reads without the grammar. A frozen
    # String carrying the core's bytes.
    def to_compiled
      Kaleidl.profile_to_compiled(self)
    end

    # Two profiles are equal when they carry the same instance
    # declarations in order — name, base, attributes, references and
    # reference positions: the loader's data, so the LML, YAML and
    # compiled realizations of the same profile compare equal.
    def ==(other)
      other.is_a?(Profile) && instance_data(self) == instance_data(other)
    end
    alias eql? ==

    def hash
      instance_data(self).hash
    end

    def labeller(name)
      @labellers[name]
    end

    def labeller_by_id(id)
      @labellers.values.find { |l| l.id == id }
    end

    def context(name)
      @contexts[name]
    end

    def template(name)
      @templates[name]
    end

    def sequence(name)
      @sequences[name]
    end

    def element(name)
      @elements[name]
    end

    def label(name)
      @labels[name]
    end

    def labeller_names
      @labellers.keys
    end

    def context_names
      @contexts.keys
    end

    def template_names
      @templates.keys
    end

    def sequence_names
      @sequences.keys
    end

    # The lint findings of this profile ({Kaleidl.lint}).
    def lint
      Kaleidl.lint(self)
    end

    private

    # The instance data two profiles compare on: each declaration's
    # name, base class, attributes and reference information, in order.
    def instance_data(profile)
      profile.instances.map do |instance|
        [instance.name, instance.base, instance.attributes,
         instance.references, instance.reference_paths, instance.override]
      end
    end
  end
end
