# frozen_string_literal: true

module Kaleidl
  module Sequences
    # Labeling formats: renders a 1-based numeric value in a particular
    # alphanumeric system (MN 112 "labeling format"). The rules are
    # data-driven from the shared builtins.json definitions.
    module Formatters
      module_function

      # Renders the 1-based integer `number` in the given format.
      #
      # @param format [String] a labeling format name
      # @param number [Integer] a positive 1-based value
      # @raise [Kaleidl::Error] on unknown format or non-positive value
      def format(format, number)
        raise Kaleidl::Error, "sequence value must be positive, got #{number}" if number.to_i < 1

        spec = Kaleidl::Builtins.formats[format]
        raise Kaleidl::Error, "unknown labeling format: #{format.inspect}" unless spec

        case spec["kind"]
        when "decimal" then number.to_s
        when "additive"
          out = additive(number, spec["table"])
          spec["lowercase"] ? out.downcase : out
        when "bijective_alpha" then bijective_alpha(number, spec)
        when "positional" then positional(spec["zero"], number)
        when "enclosed" then enclosed_number(spec, number)
        when "cjk" then east_asian_config(spec, number)
        when "ethiopic" then ethiopic_config(spec, number)
        else
          raise Kaleidl::Error, "unknown labeling format: #{format.inspect}"
        end
      end

      def roman(number)
        Formatters.format("roman_upper", number)
      end

      def alpha(number)
        Formatters.format("alpha_upper", number)
      end

      def arabic_indic(number)
        Formatters.format("arabic_indic", number)
      end

      def east_asian(format, number)
        Formatters.format(format, number)
      end

      def additive(number, table)
        result = +""
        n = number
        table.each do |value, letters|
          while n >= value && value.positive?
            result << letters
            n -= value
          end
        end
        result
      end

      def bijective_alpha(number, spec)
        radix = spec["radix"] || 26
        first = spec["first"] || 65
        Kaleidl::Sequences.digits(number, radix).map do |digit|
          (first + digit - 1).chr(Encoding::UTF_8)
        end.join
      end

      def positional(zero, number)
        number.to_s.each_char.map { |d| (zero + d.to_i).chr(Encoding::UTF_8) }.join
      end

      def enclosed_number(spec, number)
        Array(spec["ranges"]).each do |from, to, base|
          next unless number.between?(from, to)

          return (base + number - from).chr(Encoding::UTF_8)
        end
        rendered = Formatters.format(spec["fallback_format"] || "decimal", number)
        template = spec["fallback_template"]
        template ? template.gsub("{value}", rendered) : rendered
      end

      def east_asian_config(spec, number)
        units = Array(spec["units"])
        markers = [spec["thousand"], spec["hundred"], spec["ten"]]
        group_markers = Array(spec["groups"])
        mandatory = spec["mandatory_unit_on_tens"] ? true : false
        zero_on_empty = spec["zero_on_empty_position"] ? true : false
        groups = cjk_groups(number)
        out = +""
        empty_position = false
        groups.each_with_index do |group, index|
          next if group.zero?

          digits = [group / 1000, group / 100 % 10, group / 10 % 10, group % 10]
          digits.each_with_index do |digit, position|
            if digit.zero?
              empty_position = true unless out.empty?
              next
            end
            out << units[0].to_s if empty_position && zero_on_empty
            empty_position = false
            out << if position < 3
                     compound(units, digit, markers[position],
                              drop_single_unit: position == 2 && !mandatory)
                   else
                     units[digit].to_s
                   end
          end
          group_index = groups.length - index - 1
          out << group_markers[[group_index - 1, group_markers.length - 1].min].to_s if group_index.positive? && !group_markers.empty?
        end
        out
      end

      def cjk_groups(number)
        groups = []
        rest = number
        while rest.positive?
          groups.unshift(rest % 10_000)
          rest /= 10_000
        end
        groups
      end

      def compound(units, count, marker, drop_single_unit: true)
        prefix = count == 1 && drop_single_unit ? "" : units[count]
        "#{prefix}#{marker}"
      end

      def ethiopic_config(spec, number)
        return ethiopic_mark(number, 10_000, spec["ten_thousand_mark"], spec) if number >= 10_000
        return ethiopic_mark(number, 100, spec["hundred_mark"], spec) if number >= 100

        units = Array(spec["units"])
        tens = Array(spec["tens"])
        out = +""
        tens_digit, ones = number.divmod(10)
        out << tens[tens_digit - 1].to_s if tens_digit.positive?
        out << units[ones - 1].to_s if ones.positive?
        out
      end

      def ethiopic_mark(number, scale, mark, spec)
        out = +""
        count = number / scale
        out << ethiopic_config(spec, count) if count > 1
        out << mark.to_s
        rest = number % scale
        out << ethiopic_config(spec, rest) if rest.positive?
        out
      end
    end
  end
end
