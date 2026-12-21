# frozen_string_literal: true

module Kaleidl
  module Lml
    # Serializes parsed LML instances back to an LML document. The
    # output is the canonical `instance Name < Type { ... }` form:
    # references are emitted as `ref:(Name)` (their positions are
    # recorded by the parser and the YAML loader), strings are quoted
    # and escaped, integers are bare, arrays bracketed and inline
    # blocks braced. A multiline definition is written as a prose block
    # so its newlines survive both parsers.
    class Writer
      class << self
        def write(instances)
          body = instances.map { |instance| write_instance(instance) }.join("\n\n")
          "#{body}\n"
        end

        def write_instance(instance)
          lines = ["instance #{instance.name} < #{instance.base} {"]
          instance.attributes.each do |key, value|
            lines << write_attribute(key.to_s, value, instance)
          end
          lines << "}"
          lines.join("\n")
        end

        private

        def write_attribute(key, value, instance)
          path = [key]
          return "  definition {\n#{value}\n  }" if multiline_definition?(key, value)

          "  #{key} = #{format_value(value, path, instance)}"
        end

        def format_value(value, path, instance)
          case value
          when String
            reference?(instance, path) ? "ref:(#{value})" : quote(value)
          when Integer
            value.to_s
          when Array
            "[#{value.each_with_index.map { |item, i| format_value(item, path + [i], instance) }.join(", ")}]"
          when Hash
            inner = value.map do |key, nested|
              "#{key} = #{format_value(nested, path + [key], instance)}"
            end
            "{ #{inner.join(" ")} }"
          else
            raise Kaleidl::Error, "cannot serialize #{value.class} attribute #{path.join(".")}"
          end
        end

        def reference?(instance, path)
          instance.reference_paths.include?(path.join("."))
        end

        def multiline_definition?(key, value)
          key == "definition" && value.is_a?(String) && value.include?("\n")
        end

        def quote(value)
          escaped = value.gsub("\\", "\\\\")
          escaped = escaped.gsub('"', '\\"')
          escaped = escaped.gsub("\n", "\\n").gsub("\r", "\\r").gsub("\t", "\\t")
          %("#{escaped}")
        end
      end
    end
  end
end
