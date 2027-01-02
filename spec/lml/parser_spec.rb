# frozen_string_literal: true

require "spec_helper"

RSpec.describe Kaleidl::Lml::Parser do
  subject(:document) { described_class.parse(source) }

  context "with a minimal instance" do
    let(:source) do
      <<~LML
        // a comment line
        instance Foo < Bar {
          name = "the value"
          count = 3
          flag = true
          nothing = null
          ref = OtherInstance
        }
      LML
    end

    it "parses one instance" do
      expect(document.instances.size).to eq(1)
    end

    it "captures the instance name and base class" do
      instance = document.instances.first
      expect(instance.name).to eq("Foo")
      expect(instance.base).to eq("Bar")
    end

    it "parses string values" do
      expect(document.instances.first.attributes["name"]).to eq("the value")
    end

    it "parses integer values" do
      expect(document.instances.first.attributes["count"]).to eq(3)
    end

    it "parses negative integers" do
      negative = described_class.parse("instance A < NumericSequence {\n  increment = -1\n}\n")
      expect(negative.instances.first.attributes["increment"]).to eq(-1)
    end

    it "parses leading-zero integers as decimal, not octal" do
      # Integer(str) without a base reads a leading zero as octal and
      # raises on 8/9 (fuzz finding, kaleidl/kaleidl#165); the core
      # parses the same integer token in base 10.
      leading = described_class.parse(
        "instance A < NumericSequence {\n  increment = 0000000001071858767\n}\n",
      )
      expect(leading.instances.first.attributes["increment"]).to eq(1_071_858_767)
      eight = described_class.parse(
        "instance A < NumericSequence {\n  increment = 008\n}\n",
      )
      expect(eight.instances.first.attributes["increment"]).to eq(8)
    end

    it "rejects the ruzzy crash bytes with Kaleidl::ParseError" do
      # The leading-zero token must reach the tokenizer, which then rejects
      # the stray "?" — never a raw ArgumentError (kaleidl/kaleidl#165).
      bytes = "\n,\n0000000001071858767?777777777777777777777777577777777\n\x03".b
      expect { described_class.parse(bytes) }.to raise_error(Kaleidl::ParseError)
    end

    it "parses true, false and null as bare references" do
      attrs = document.instances.first.attributes
      expect(attrs["flag"]).to eq("true")
      expect(attrs["nothing"]).to eq("null")
      expect(document.instances.first.references).to include("true", "null")
    end

    it "parses bare references as strings" do
      expect(document.instances.first.attributes["ref"]).to eq("OtherInstance")
    end

    it "strips comments" do
      expect(document.instances.first.attributes).not_to include("a")
    end

    it "accepts definition = value as an ordinary assignment" do
      doc = described_class.parse('instance A < T { definition = "ordinary" }')
      expect(doc.instances.first.attributes["definition"]).to eq("ordinary")
    end

    it "rejects the shorthand on a non-definition attribute" do
      expect { described_class.parse('instance A < T { name "x" }') }
        .to raise_error(Kaleidl::ParseError)
    end
  end

  context "with lists" do
    let(:source) do
      <<~LML
        instance Style < LabelStyle {
          labellers = ["id:clause_labeller", "id:figure_labeller"]
          templates = [ClauseTemplate, FigureTemplate]
          mixed = ["text", Other, 42]
        }
      LML
    end

    it "parses quoted list items" do
      expect(document.instances.first.attributes["labellers"])
        .to eq(["id:clause_labeller", "id:figure_labeller"])
    end

    it "parses reference list items" do
      expect(document.instances.first.attributes["templates"])
        .to eq(["ClauseTemplate", "FigureTemplate"])
    end

    it "parses mixed list items" do
      expect(document.instances.first.attributes["mixed"])
        .to eq(["text", "Other", 42])
    end
  end

  context "with a nested map" do
    let(:source) do
      <<~LML
        instance T < LabelTemplate {
          pattern = "NOTE %n"
          condition = {
            type = "element_count_gt"
            threshold = 1
          }
        }
      LML
    end

    it "parses the nested map into a hash" do
      expect(document.instances.first.attributes["condition"]).to eq(
        "type" => "element_count_gt", "threshold" => 1
      )
    end

    it "rejects an isa statement inside the nested map" do
      expect {
        described_class.parse("instance T < LabelTemplate {\n  condition = { isa Base }\n}")
      }.to raise_error(Kaleidl::ParseError)
    end
  end

  context "with definition blocks" do
    let(:source) do
      <<~LML
        instance S < LabelStyle {
          definition {
            The ISO/IEC label style originates from:
            * the ISO/IEC Directives, Part 2
            * the ISO House Style.
          }
          short = "one line"
        }
        instance T < LabelStyle {
          definition "inline definition"
        }
      LML
    end

    it "captures multi-line free text verbatim" do
      definition = document.instances.first.attributes["definition"]
      expect(definition).to include("ISO/IEC Directives, Part 2")
      expect(definition).to include("* the ISO House Style.")
    end

    it "keeps slashes inside definition blocks" do
      expect(document.instances.first.attributes["definition"])
        .to include("ISO/IEC")
    end

    it "parses inline string definitions" do
      expect(document.instances.last.attributes["definition"])
        .to eq("inline definition")
    end
  end

  context "with an unbased instance" do
    let(:source) { "instance Foo {\n  x = 1\n}\n" }

    it "parses without a base class" do
      expect(document.instances.first.base).to be_nil
    end
  end

  context "with comments" do
    let(:source) do
      <<~LML
        // leading comment
        instance Foo < Bar {
          x = 1 // trailing comment
        }
      LML
    end

    it "strips line comments" do
      expect(document.instances.first.attributes["x"]).to eq(1)
    end

    it "rejects C-style block comments like the sealed grammar" do
      expect { described_class.parse("/* block */\ninstance Foo < Bar { x = 1 }") }
        .to raise_error(Kaleidl::ParseError)
    end
  end

  context "with malformed input" do
    it "raises Kaleidl::ParseError on a missing brace" do
      expect { described_class.parse("instance Foo < Bar {\n  x = 1\n") }
        .to raise_error(Kaleidl::ParseError)
    end

    it "raises Kaleidl::ParseError on stray characters" do
      expect { described_class.parse("$$$") }.to raise_error(Kaleidl::ParseError)
    end

    it "raises Kaleidl::ParseError on an unterminated string" do
      expect { described_class.parse(%{instance Foo < Bar {\n  x = "open\n}\n}) }
        .to raise_error(Kaleidl::ParseError)
    end

    it "raises Kaleidl::ParseError on a raw newline inside a string" do
      expect { described_class.parse(%{instance Foo < Bar { x = "a\nb" }}) }
        .to raise_error(Kaleidl::ParseError)
    end

    it "raises Kaleidl::ParseError on a raw tab inside a string" do
      expect { described_class.parse("instance Foo < Bar { x = \"a\tb\" }") }
        .to raise_error(Kaleidl::ParseError)
    end

    it "accepts escaped control characters in a string" do
      doc = described_class.parse('instance Foo < Bar { x = "a\\nb" }')
      expect(doc.instances.first.attributes["x"]).to eq("a\nb")
    end

    it "raises Kaleidl::ParseError on a minus without digits" do
      expect { described_class.parse("instance Foo < Bar { x = - }") }
        .to raise_error(Kaleidl::ParseError)
    end

    it "raises Kaleidl::ParseError on a number where an attribute name belongs" do
      expect { described_class.parse("instance Foo < Bar { 5 }") }
        .to raise_error(Kaleidl::ParseError)
    end

    it "raises Kaleidl::ParseError on a negative number where an attribute name belongs" do
      expect { described_class.parse("instance Foo < Bar { -1 }") }
        .to raise_error(Kaleidl::ParseError)
    end
  end
end
