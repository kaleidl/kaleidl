# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "tmpdir"

RSpec.describe "LML modules" do
  let(:base_module) do
    <<~LML
      LabelStyle "S" {
        name = "Tiny"
        labellers = ["id:l"]
        contexts = [C]
        templates = [T]
        sequences = [DecimalNumericSequence]
      }
      LabelContext "C" {
        name = "document"
      }
      LabelTemplate "T" {
        pattern = "%n"
      }
      Labeller "L" {
        id = "l"
        type = "clause"
        context = ref:(C)
        template = ref:(T)
        sequence = ref:(DecimalNumericSequence)
      }
    LML
  end

  # Writes `files` (name => body) under a scratch directory and yields
  # its path; the directory is removed when the block returns.
  def scratch(files)
    Dir.mktmpdir("kaleidl-lml-modules") do |dir|
      files.each do |name, body|
        path = File.join(dir, name)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, body)
      end
      yield dir
    end
  end

  # The composed instance names in profile order, read through the
  # canonical LML rendering.
  def instance_order(profile)
    profile.to_lml.scan(/^instance (\S+) < (\S+)/).map(&:first)
  end

  describe Kaleidl::Lml::Parser do
    it "records top-level import directives in file order" do
      document = described_class.parse(<<~LML)
        import "a.lml"
        import "dir/b.lml"
      LML

      expect(document.imports).to eq(["a.lml", "dir/b.lml"])
      expect(document.instances).to be_empty
    end

    it "records imports alongside instances" do
      document = described_class.parse(<<~LML)
        import "a.lml"
        LabelStyle "S" {
          name = "S"
        }
        import "b.lml"
      LML

      expect(document.imports).to eq(["a.lml", "b.lml"])
      expect(document.instances.map(&:name)).to eq(["S"])
    end

    it "records an empty import path so the loader can refuse it" do
      document = described_class.parse(%(import ""\n))

      expect(document.imports).to eq([""])
    end

    it "does not take a type named import for a directive" do
      document = described_class.parse(<<~LML)
        import {
          isa LabelStyle;
          name = "import"
        }
      LML

      expect(document.imports).to be_empty
      expect(document.instances.first.name).to eq("import")
      expect(document.instances.first.base).to eq("LabelStyle")
    end

    it "flags an override instance and leaves ordinary instances unflagged" do
      document = described_class.parse(<<~LML)
        override LabelStyle "S" {
          name = "S"
        }
        LabelStyle "T" {
          name = "T"
        }
      LML

      expect(document.instances.map(&:override)).to eq([true, false])
    end

    it "accepts override before the instance header form" do
      document = described_class.parse(<<~LML)
        override instance A < LabelStyle {
          name = "A"
        }
      LML

      instance = document.instances.first
      expect(instance.name).to eq("A")
      expect(instance.base).to eq("LabelStyle")
      expect(instance.override?).to be true
    end

    it "accepts override before the isa body form" do
      document = described_class.parse(<<~LML)
        override LabelStyle {
          isa LabelStyle;
          name = "A"
        }
      LML

      instance = document.instances.first
      expect(instance.name).to eq("LabelStyle")
      expect(instance.base).to eq("LabelStyle")
      expect(instance.override?).to be true
    end

    it "does not take a name starting with override for the keyword" do
      document = described_class.parse(<<~LML)
        overrideFoo "N" {
          name = "N"
        }
      LML

      instance = document.instances.first
      expect(instance.name).to eq("N")
      expect(instance.base).to eq("overrideFoo")
      expect(instance.override).to be false
    end

    it "requires whitespace after the override keyword" do
      document = described_class.parse(%(override"L" {\n  name = "L"\n}\n))

      instance = document.instances.first
      expect(instance.name).to eq("L")
      expect(instance.base).to eq("override")
      expect(instance.override).to be false
    end
  end

  describe "an import without a base path and a bare override" do
    it "refuses an import in a source string" do
      expect { Kaleidl.load_lml(%(import "base.lml"\n)) }
        .to raise_error(
          Kaleidl::ParseError,
          'LML import "base.lml" requires a base path: load the profile ' \
          "from a file (load_lml_file) or pass its directory " \
          "(load_lml_with_base)",
        )
    end

    it "refuses an override in a source string" do
      expect { Kaleidl.load_lml(%(override LabelStyle "S" {\n  name = "S"\n}\n)) }
        .to raise_error(
          Kaleidl::ParseError,
          'override of instance "S": no imported base instance to replace',
        )
    end

    it "refuses an empty import path" do
      expect { Kaleidl.load_lml(%(import ""\n)) }
        .to raise_error(Kaleidl::ParseError, "LML import: the path is empty")
    end

    it "refuses an empty import path from a file" do
      scratch("empty.lml" => %(import ""\n)) do |dir|
        expect { Kaleidl.load_profile(File.join(dir, "empty.lml")) }
          .to raise_error(Kaleidl::ParseError, "LML import: the path is empty")
      end
    end
  end

  describe "file loading" do
    it "composes an imported module and replaces an override in place" do
      child = <<~LML
        import "base.lml"

        override LabelTemplate "T" {
          pattern = "X%n"
        }

        override Labeller "L" {
          id = "l2"
          type = "clause"
          context = ref:(C)
          template = ref:(T)
          sequence = ref:(DecimalNumericSequence)
        }

        LabelTemplate "U" {
          pattern = "U%n"
        }
      LML

      scratch("base.lml" => base_module, "child.lml" => child) do |dir|
        profile, composed = Kaleidl::ProfileLoader.load_lml_file_with_imports(
          File.join(dir, "child.lml"),
        )

        expect(instance_order(profile)).to eq(%w[S C T L U])
        expect(profile.labeller("L").id).to eq("l2")
        expect(profile.template("T").pattern).to eq("X%n")
        expect(profile.template("U").pattern).to eq("U%n")
        expect(profile.labeller("L").template.first.pattern).to eq("X%n")
        expect(composed.size).to eq(2)
        expect(composed[0]).to eq(File.realpath(File.join(dir, "base.lml")))
        expect(composed[1]).to eq(File.realpath(File.join(dir, "child.lml")))
      end
    end

    it "resolves imports through Kaleidl.load_profile" do
      child = <<~LML
        import "base.lml"

        override Labeller "L" {
          id = "l2"
          type = "clause"
          context = ref:(C)
          template = ref:(T)
          sequence = ref:(DecimalNumericSequence)
        }
      LML

      scratch("base.lml" => base_module, "child.lml" => child) do |dir|
        profile = Kaleidl.load_profile(File.join(dir, "child.lml"))

        expect(profile.style.name).to eq("Tiny")
        expect(profile.labeller("L").id).to eq("l2")
      end
    end

    it "keeps the composed profile equal to its flattened LML round trip" do
      child = <<~LML
        import "base.lml"

        LabelTemplate "U" {
          pattern = "U%n"
        }
      LML

      scratch("base.lml" => base_module, "child.lml" => child) do |dir|
        profile = Kaleidl.load_profile(File.join(dir, "child.lml"))
        flat = Kaleidl.load_lml(profile.to_lml)

        expect(instance_order(flat)).to eq(instance_order(profile))
        expect(flat.style.name).to eq("Tiny")
        expect(flat.template("U").pattern).to eq("U%n")
        expect(Ractor.shareable?(profile)).to be true
      end
    end

    it "resolves nested imports relative to the importing file's directory" do
      mid = <<~LML
        import "deep/base.lml"

        LabelTemplate "U" {
          pattern = "U%n"
        }
      LML
      root = <<~LML
        import "mid.lml"

        LabelTemplate "V" {
          pattern = "V%n"
        }
      LML

      scratch(
        "deep/base.lml" => base_module,
        "mid.lml" => mid,
        "root.lml" => root,
      ) do |dir|
        profile, composed = Kaleidl::ProfileLoader.load_lml_file_with_imports(
          File.join(dir, "root.lml"),
        )

        expect(profile.template_names).to contain_exactly("T", "U", "V")
        expect(composed.map { |path| File.basename(path) })
          .to eq(%w[base.lml mid.lml root.lml])
      end
    end

    it "loads a diamond import once" do
      scratch(
        "base.lml" => base_module,
        "b.lml" => %(import "base.lml"\n),
        "c.lml" => %(import "base.lml"\n),
      ) do |dir|
        profile = Kaleidl.load_lml_with_base(
          %(import "b.lml"\nimport "c.lml"\n),
          dir,
        )

        expect(instance_order(profile)).to eq(%w[S C T L])
        expect(profile.style.name).to eq("Tiny")
      end
    end

    it "reports an import cycle with the canonical path chain" do
      scratch(
        "a.lml" => %(import "b.lml"\n),
        "b.lml" => %(import "a.lml"\n),
      ) do |dir|
        real = File.realpath(dir)
        a = File.join(real, "a.lml")
        b = File.join(real, "b.lml")

        expect { Kaleidl.load_profile(a) }
          .to raise_error(Kaleidl::ParseError) { |error|
            expect(error.message).to eq("LML import cycle: #{a} -> #{b} -> #{a}")
          }
      end
    end

    it "names the missing file when an import cannot be read" do
      scratch("base.lml" => base_module) do |dir|
        expect { Kaleidl.load_lml_with_base(%(import "absent.lml"\n), dir) }
          .to raise_error(Kaleidl::ParseError, /cannot read .*absent\.lml/)
      end
    end
  end

  describe "override errors" do
    it "refuses an override of an undeclared name with the source origin" do
      scratch("base.lml" => base_module) do |dir|
        source = <<~LML
          import "base.lml"

          override LabelTemplate "Nope" {
            pattern = "%n"
          }
        LML

        expect { Kaleidl.load_lml_with_base(source, dir) }
          .to raise_error(
            Kaleidl::ParseError,
            'override of instance "Nope": no instance of that name is ' \
            "declared (<source>)",
          )
      end
    end

    it "refuses an override of an undeclared name with the file origin" do
      child = <<~LML
        import "base.lml"

        override LabelTemplate "Nope" {
          pattern = "%n"
        }
      LML

      scratch("base.lml" => base_module, "child.lml" => child) do |dir|
        child_path = File.realpath(File.join(dir, "child.lml"))

        expect { Kaleidl.load_profile(child_path) }
          .to raise_error(
            Kaleidl::ParseError,
            'override of instance "Nope": no instance of that name is ' \
            "declared (#{child_path})",
          )
      end
    end

    it "refuses an override that changes the instance type" do
      scratch("base.lml" => base_module) do |dir|
        source = <<~LML
          import "base.lml"

          override LabelStyle "L" {
            name = "S"
          }
        LML

        expect { Kaleidl.load_lml_with_base(source, dir) }
          .to raise_error(
            Kaleidl::ParseError,
            'override of instance "L" changes its type from "Labeller" ' \
            'to "LabelStyle" (<source>)',
          )
      end
    end

    it "refuses a duplicate name without override, naming both origins" do
      scratch("base.lml" => base_module) do |dir|
        base_path = File.realpath(File.join(dir, "base.lml"))
        source = <<~LML
          import "base.lml"

          LabelStyle "L" {
            name = "S"
          }
        LML

        expect { Kaleidl.load_lml_with_base(source, dir) }
          .to raise_error(
            Kaleidl::ParseError,
            "duplicate instance name in profile: L " \
            "(declared in #{base_path} and <source>)",
          )
      end
    end
  end

  describe "Kaleidl.load_lml_with_base" do
    it "resolves imports from the base directory" do
      child = <<~LML
        import "base.lml"

        override Labeller "L" {
          id = "l3"
          type = "clause"
          context = ref:(C)
          template = ref:(T)
          sequence = ref:(DecimalNumericSequence)
        }
      LML

      scratch("base.lml" => base_module) do |dir|
        profile = Kaleidl.load_lml_with_base(child, dir)

        expect(profile.style.name).to eq("Tiny")
        expect(profile.labeller("L").id).to eq("l3")
      end
    end

    it "is exposed through ProfileLoader" do
      scratch("base.lml" => base_module) do |dir|
        profile = Kaleidl::ProfileLoader.load_lml_with_base(
          %(import "base.lml"\n),
          dir,
        )

        expect(profile.style.name).to eq("Tiny")
      end
    end
  end
end
