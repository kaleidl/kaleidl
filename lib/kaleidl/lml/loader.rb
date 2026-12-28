# frozen_string_literal: true

module Kaleidl
  module Lml
    # Loads an LML profile together with the modules it imports
    # (kaleidl/kaleidl-rs#87). An `import "path"` directive resolves
    # relative to the importing file's directory, depth-first in file
    # order; a diamond import loads once (canonical-path dedupe); a
    # cycle is an error.
    #
    # Imported instances come first in import order (their own overrides
    # applied in place), then the importing file's own instances in file
    # order. An `override` replaces the same-named instance at its
    # position (the instance type must not change); an undeclared name
    # without `override` is a duplicate-instance error naming both
    # origins. Mirrors the Rust core's `LmlLoader`.
    class Loader
      attr_reader :instances, :composed

      class << self
        def check_import_paths(imports)
          imports.each do |import|
            raise Kaleidl::ParseError, "LML import: the path is empty" if import.empty?
          end
        end
      end

      def initialize
        @instances = []
        @origins = []
        @index = {}
        @composed = []
        @loaded = {}
        @stack = []
      end

      # Loads one LML file and the modules it imports. A missing or
      # unreadable file raises `cannot read <path>: ...`.
      def load_file(path)
        canonical = canonical_path(path)
        if @stack.include?(canonical)
          chain = @stack + [canonical]
          raise Kaleidl::ParseError, "LML import cycle: #{chain.join(" -> ")}"
        end
        return self if @loaded[canonical]

        document = parse_module(read_source(canonical))
        dir = File.dirname(canonical)
        @stack.push(canonical)
        document.imports.each do |import|
          load_file(File.expand_path(import, dir))
        end
        @stack.pop
        merge(document.instances, canonical)
        @loaded[canonical] = true
        @composed << canonical
        self
      end

      # Parses LML source with a base directory its `import` paths
      # resolve from — the string API's form of #load_file. The source
      # itself has no path on disk; its origin is `<source>`.
      def load_source(source, base_path)
        document = parse_module(source)
        document.imports.each do |import|
          load_file(File.expand_path(import, base_path))
        end
        merge(document.instances, "<source>")
        self
      end

      # Merges one module's instances into the composition: an
      # `override` replaces the same-named instance at its position
      # (the instance type must not change); an unmarked duplicate is
      # refused, naming both origins.
      def merge(instances, origin)
        instances.each do |instance|
          if instance.override
            merge_override(instance, origin)
          else
            merge_plain(instance, origin)
          end
        end
        self
      end

      private

      def merge_override(instance, origin)
        name = instance.name
        position = @index[name]
        unless position
          raise Kaleidl::ParseError,
            "override of instance #{name.inspect}: no instance of that " \
            "name is declared (#{origin})"
        end
        current = @instances[position]
        if current.base != instance.base
          raise Kaleidl::ParseError,
            "override of instance #{name.inspect} changes its type from " \
            "#{current.base.inspect} to #{instance.base.inspect} (#{origin})"
        end
        @instances[position] = instance
      end

      def merge_plain(instance, origin)
        name = instance.name
        if (position = @index[name])
          raise Kaleidl::ParseError,
            "duplicate instance name in profile: #{name} " \
            "(declared in #{@origins[position]} and #{origin})"
        end
        @index[name] = @instances.length
        @instances << instance
        @origins << origin
      end

      def parse_module(source)
        document = Parser.parse(source)
        self.class.check_import_paths(document.imports)
        document
      end

      def canonical_path(path)
        File.realpath(path)
      rescue SystemCallError => e
        raise Kaleidl::ParseError, "cannot read #{path}: #{e.message}"
      end

      def read_source(canonical)
        File.read(canonical, encoding: "UTF-8")
      rescue SystemCallError => e
        raise Kaleidl::ParseError, "cannot read #{canonical}: #{e.message}"
      end
    end
  end
end
