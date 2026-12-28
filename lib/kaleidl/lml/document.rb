# frozen_string_literal: true

module Kaleidl
  module Lml
    # The parse result of a `.lml` document: the ordered list of its
    # instance declarations and its top-level `import "path"` directives
    # in file order (kaleidl/kaleidl-rs#87).
    class Document
      attr_reader :instances, :imports

      def initialize(instances: [], imports: [])
        @instances = instances
        @imports = imports
      end

      def add_instance(instance)
        @instances << instance
        instance
      end

      def add_import(path)
        @imports << path
        path
      end

      # The first instance with the given name, if any.
      def instance_named(name)
        @instances.find { |i| i.name == name }
      end

      # All instances whose base class name matches `base`.
      def instances_of_base(base)
        @instances.select { |i| i.base == base }
      end
    end
  end
end
