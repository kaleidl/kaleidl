# frozen_string_literal: true

module Kaleidl
  # CLDR cardinal plural categories for Fluent selector keys.
  #
  # Integer operands only (label counters). Fractional values and
  # unknown locales yield nil, so the selector falls through to its
  # default variant. Rules mirror kaleidl-rs `src/plural.rs`.
  module Plural
    ONE_TWO_OTHER_SIMPLE = %w[en de nl sv da no nb nn fi et hu tr el es it pt
                              ca eu gl bg sq ka af sw zu xh].freeze
    ZERO_ONE_FRENCH = %w[fr ff hy kab ak ln mg pa si hi bn gu fil tl].freeze
    OTHER_ONLY = %w[ja zh ko th vi id ms my km lo bo jv].freeze

    module_function

    def category(locale, value)
      n = Integer(value.to_s, exception: false)
      return nil if n.nil? || n.negative?

      lang = locale.to_s.split(/[-_]/, 2).first.to_s.downcase
      case lang
      when *OTHER_ONLY then "other"
      when *ZERO_ONE_FRENCH then (n == 0 || n == 1) ? "one" : "other"
      when *ONE_TWO_OTHER_SIMPLE then n == 1 ? "one" : "other"
      when "ru", "uk", "be", "sr", "hr", "bs", "sh" then slavic(n)
      when "pl" then polish(n)
      when "cs", "sk" then n == 1 ? "one" : (2..4).cover?(n) ? "few" : "other"
      when "sl"
        case n % 100
        when 1 then "one"
        when 2 then "two"
        when 3, 4 then "few"
        else "other"
        end
      when "lt"
        m10 = n % 10
        m100 = n % 100
        if m10 == 1 && !(11..19).cover?(m100) then "one"
        elsif (2..9).cover?(m10) && !(11..19).cover?(m100) then "few"
        else "other"
        end
      when "lv"
        m10 = n % 10
        m100 = n % 100
        if m10 == 1 && m100 != 11 then "one"
        elsif m10 == 0 || (11..19).cover?(m100) then "zero"
        else "other"
        end
      when "ro", "mo"
        if n == 1 then "one"
        elsif n == 0 || (1..19).cover?(n % 100) then "few"
        else "other"
        end
      when "ga"
        case n
        when 1 then "one"
        when 2 then "two"
        when 3..6 then "few"
        when 7..10 then "many"
        else "other"
        end
      when "gd"
        case n
        when 1, 11 then "one"
        when 2, 12 then "two"
        when 3..10, 13..19 then "few"
        else "other"
        end
      when "cy"
        case n
        when 0 then "zero"
        when 1 then "one"
        when 2 then "two"
        when 3 then "few"
        when 6 then "many"
        else "other"
        end
      when "is" then n % 10 == 1 && n % 100 != 11 ? "one" : "other"
      when "mk" then n % 10 == 1 && n != 11 ? "one" : "other"
      when "mt"
        m100 = n % 100
        if n == 1 then "one"
        elsif n == 0 || (2..10).cover?(m100) then "few"
        elsif (11..19).cover?(m100) then "many"
        else "other"
        end
      when "he", "iw"
        if n == 1 then "one"
        elsif n == 2 then "two"
        elsif n != 0 && (n % 10).zero? then "many"
        else "other"
        end
      when "ar", "ars"
        m100 = n % 100
        if n == 0 then "zero"
        elsif n == 1 then "one"
        elsif n == 2 then "two"
        elsif (3..10).cover?(m100) then "few"
        elsif (11..99).cover?(m100) then "many"
        else "other"
        end
      end
    end

    def slavic(n)
      m10 = n % 10
      m100 = n % 100
      if m10 == 1 && m100 != 11 then "one"
      elsif (2..4).cover?(m10) && !(12..14).cover?(m100) then "few"
      else "many"
      end
    end

    def polish(n)
      m10 = n % 10
      m100 = n % 100
      if n == 1 then "one"
      elsif (2..4).cover?(m10) && !(12..14).cover?(m100) then "few"
      else "many"
      end
    end
  end
end
