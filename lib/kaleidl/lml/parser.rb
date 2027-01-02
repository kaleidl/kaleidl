# frozen_string_literal: true

module Kaleidl
  module Lml
    # Parser for the subset of the LutaML instance syntax that MN 112
    # profiles are written in:
    #
    #     // comment
    #     instance Name < BaseClass {
    #       attr = "string"
    #       ref = BareReference
    #       count = 3
    #       list = ["a", OtherRef, 3]
    #       condition = { type = "x"  threshold = 1 }
    #       definition { free text
    #         * with bullets }
    #       definition "one line"
    #     }
    #
    # The MN 112 profile syntax uses unquoted instance names and `<`
    # inheritance; the released LutaML grammar (lutaml-lml) spells
    # inheritance as an `isa Base;` body statement with quoted instance
    # names. This parser accepts both spellings, the `Type "Name"` header
    # and the generic value forms above.
    #
    # Top-level `import "path"` directives are recorded on the
    # Document (`imports`) and an `override` keyword prefix before an
    # instance header is recorded on the Instance (`override`)
    # (kaleidl/kaleidl-rs#87). The `override` keyword requires
    # whitespace immediately after it: an identifier that merely starts
    # with `override` (e.g. `overrideFoo "N" { ... }`) is an ordinary
    # type/name.
    class Parser
      def self.parse(text)
        new(text).parse
      end

      def initialize(text)
        @tokens = Lexer.new(text).tokens
        @pos = 0
        @pending_isa = nil
      end

      def parse
        document = Document.new
        until (@pos >= @tokens.size || peek.nil? || peek == [:punct, ""])
          parse_statement(document)
        end
        document
      end

      private

      def peek(offset = 0)
        @tokens[@pos + offset]
      end

      def advance
        token = @tokens[@pos]
        @pos += 1
        token
      end

      def expect(type, value = nil)
        token = advance
        unless token && token[0] == type && (value.nil? || token[1] == value)
          raise ParseError,
            "expected #{value || type} at token #{@pos - 1}, got " \
            "#{token ? token.inspect : "end of input"}"
        end
        token
      end

      def parse_statement(document)
        if import_statement?
          document.add_import(parse_import)
        else
          document.add_instance(parse_instance)
        end
      end

      # `import "path"` — the ident `import` followed by a string. A
      # `import Foo { ... }` (or a type name merely starting with
      # `import`) is an instance, not a directive.
      def import_statement?
        token = peek
        token && token[0] == :ident && token[1].casecmp?("import") &&
          peek(1)&.first == :string
      end

      def parse_import
        expect(:ident)
        expect(:string)[1]
      end

      # The `override` keyword prefix requires whitespace immediately
      # after it — the sealed grammar's `override_kw`; the lexer records
      # on every identifier token whether whitespace followed it.
      def override_keyword?(token)
        token && token[0] == :ident && token[1].casecmp?("override") &&
          token[2]
      end

      def parse_instance
        override = false
        if override_keyword?(peek)
          advance
          override = true
        end
        token = advance
        raise ParseError, "expected an instance declaration, got #{token.inspect}" unless token&.first == :ident

        if token[1].casecmp?("instance")
          parse_typed_instance(nil, override: override)
        elsif peek && peek.first == :string
          # MN 112 LML realization form: `Type "Name" { ... }`
          parse_typed_instance(token[1], override: override)
        else
          # lutaml-lml form: `Type { isa Base; ... }` — the isa body
          # statement supplies the base class.
          expect(:punct, "{")
          @current_refs = []
          @current_ref_paths = []
          attributes = parse_body
          expect(:punct, "}")
          base = @pending_isa
          @pending_isa = nil
          raise Kaleidl::ParseError,
            "instance #{token[1].inspect} declares no base class (use " \
            "`instance Name < Base`, `Type \"Name\"`, or an `isa` statement)" unless base

          Instance.new(name: token[1], base: base, attributes: attributes,
                       references: @current_refs.uniq,
                       reference_paths: @current_ref_paths.uniq,
                       override: override)
        end
      end

      # `instance Name [< Base] { ... }` (draft) and, when `type` is
      # given, the MN 112 realization form `Type "Name" { ... }`.
      def parse_typed_instance(type, override: false)
        name = parse_name
        base = type
        if base.nil? && peek && peek == [:punct, "<"]
          advance
          base = expect(:ident)[1]
        end
        expect(:punct, "{")
        @current_refs = []
        @current_ref_paths = []
        attributes = parse_body
        expect(:punct, "}")
        # lutaml-lml spells inheritance as a body statement (`isa Base;`)
        # rather than the MN 112 `< Base` form; both are accepted.
        base ||= @pending_isa
        @pending_isa = nil
        Instance.new(name: name, base: base, attributes: attributes,
                     references: @current_refs.uniq,
                     reference_paths: @current_ref_paths.uniq,
                     override: override)
      end

      def parse_name
        token = peek
        case token&.first
        when :ident
          advance[1]
        when :string
          advance[1]
        else
          raise ParseError, "expected instance name, got #{token.inspect}"
        end
      end

      def parse_body(allow_isa: true, path: [])
        attributes = {}
        until (@pos >= @tokens.size || peek == [:punct, "}"])
          parse_body_entry(attributes, allow_isa, path)
        end
        attributes
      end

      def parse_body_entry(attributes, allow_isa = true, path = [])
        token = advance
        raise ParseError, "unexpected token #{token.inspect} in instance body" unless token

        if token[0] == :ident && token[1] == "definition" && peek != [:punct, "="]
          attributes["definition"] = parse_definition
        elsif allow_isa && token[0] == :ident &&
              token[1].casecmp?("isa") && peek != [:punct, "="]
          @pending_isa = expect(:ident)[1]
          advance if peek && peek == [:punct, ";"]
        else
          raise ParseError, "expected attribute name, got #{token.inspect}" unless token[0] == :ident

          attributes[token[1]] = parse_assignment_value(path + [token[1]])
        end
      end

      def parse_assignment_value(path = [])
        expect(:punct, "=")
        parse_value(path)
      end

      def record_reference(name, path)
        @current_refs << name
        @current_ref_paths << path.join(".")
      end

      def parse_definition
        token = peek
        case token&.first
        when :raw_block
          advance[1]
        when :string
          advance[1]
        else
          expect(:string)[1]
        end
      end

      def parse_value(path = [])
        token = peek
        case token&.first
        when :string
          advance[1]
        when :number
          advance[1]
        when :ident
          ident = advance[1]
          if ident == "ref"
            # MN 112 LML realization reference: ref:(Name) — equivalent
            # to the draft syntax's bare identifier, recorded as a
            # reference either way.
            expect(:punct, ":")
            expect(:punct, "(")
            name = parse_name
            expect(:punct, ")")
            record_reference(name, path)
            name
          else
            # Bare identifier reference (e.g. `sequence = Foo`), including
            # the bare words true/false/null — the sealed grammar treats
            # all of them as symbols.
            record_reference(ident, path)
            ident
          end
        when :punct
          if token == [:punct, "["]
            parse_list(path)
          elsif token == [:punct, "{"]
            parse_map(path)
          else
            raise ParseError, "unexpected token #{token.inspect} in value position"
          end
        else
          raise ParseError, "expected value, got #{token.inspect}"
        end
      end

      def parse_list(path = [])
        expect(:punct, "[")
        items = []
        until (peek == [:punct, "]"])
          items << parse_value(path + [items.size])
          if peek == [:punct, ","]
            advance
          else
            break
          end
        end
        expect(:punct, "]")
        items
      end

      def parse_map(path = [])
        expect(:punct, "{")
        attributes = parse_body(allow_isa: false, path: path)
        expect(:punct, "}")
        attributes
      end

      # Turns `.lml` source text into a flat token stream. `//` line
      # comments are dropped. Identifier tokens are
      # `[:ident, name, whitespace_after]`: the third element records
      # whether literal whitespace immediately followed the identifier
      # (the `override` keyword requires it, kaleidl/kaleidl-rs#87).
      class Lexer
        WHITESPACE = " \t\r\n"

        def initialize(text)
          @text = text.to_s
          @pos = 0
          @size = @text.length
          @pending = []
        end

        def tokens
          result = []
          until eos?
            result << next_token
          end
          result
        end

        private

        def eos?
          @pos >= @size
        end

        def next_token
          return @pending.shift unless @pending.empty?

          skip_whitespace_and_comments
          return [:punct, ""] if eos?

          ch = @text[@pos]
          case ch
          when "{", "}", "[", "]", "=", ",", "<", ";", ":", "(", ")"
            @pos += 1
            [:punct, ch]
          when '"'
            lex_string
          when /\d/
            lex_number
          when /[A-Za-z_]/
            lex_ident
          when "-"
            lex_number
          else
            raise ParseError,
              "unexpected character #{ch.inspect} at offset #{@pos}"
          end
        end

        def skip_whitespace_and_comments
          until eos?
            ch = @text[@pos]
            if ch =~ /\s/
              @pos += 1
            elsif @text[@pos, 2] == "//"
              skip_until_newline
            else
              break
            end
          end
        end

        def skip_until_newline
          while @pos < @size && @text[@pos] != "\n"
            @pos += 1
          end
        end

        def lex_string
          @pos += 1
          buffer = +""
          until eos? || @text[@pos] == '"'
            ch = @text[@pos]
            if ch == "\\"
              @pos += 1
              buffer << unescape
            elsif ch.ord < 0x20
              raise ParseError, "control character in string at offset #{@pos}"
            else
              buffer << ch
              @pos += 1
            end
          end
          raise ParseError, "unterminated string at offset #{@pos}" if eos?

          @pos += 1
          [:string, buffer]
        end

        def unescape
          raise ParseError, "unterminated escape at offset #{@pos}" if eos?

          ch = @text[@pos]
          @pos += 1
          { "n" => "\n", "t" => "\t", '"' => '"', "\\" => "\\" }.fetch(ch, ch)
        end

        def lex_number
          start = @pos
          @pos += 1 if @text[@pos] == "-"
          digits = @pos
          @pos += 1 while !eos? && @text[@pos] =~ /\d/
          raise ParseError, "invalid number at offset #{start}" if @pos == digits

          # Base 10 explicitly: Integer(str) reads a leading zero as octal
          # and raises on 8/9 (fuzz finding, kaleidl/kaleidl#165); the core
          # parses the same token with str::parse::<i64>() (base 10).
          [:number, Integer(@text[start...@pos], 10)]
        end

        def lex_ident
          start = @pos
          @pos += 1 while !eos? && @text[@pos] =~ /[A-Za-z0-9_]/
          ident = @text[start...@pos]
          whitespace_after = !eos? && WHITESPACE.include?(@text[@pos])
          if ident == "definition" && next_nonspace_char == "{"
            @pending << [:raw_block, scan_raw_block]
          end
          [:ident, ident, whitespace_after]
        end

        def next_nonspace_char
          i = @pos
          i += 1 while i < @size && @text[i] =~ /\s/
          @text[i]
        end

        # `definition { ... }` blocks contain free text (bullets, nested
        # braces, slashes, newlines); it is consumed verbatim up to the
        # matching closing brace.
        def scan_raw_block
          i = @pos
          i += 1 while i < @size && @text[i] =~ /\s/
          raise ParseError, "unterminated definition block" if i >= @size || @text[i] != "{"

          i += 1
          depth = 1
          start = i
          while i < @size
            ch = @text[i]
            if ch == "{"
              depth += 1
            elsif ch == "}"
              depth -= 1
              break if depth.zero?
            end
            i += 1
          end
          raise ParseError, "unterminated definition block" if depth.positive?

          @pos = i + 1
          @text[start...i].strip
        end
      end
    end
  end
end
