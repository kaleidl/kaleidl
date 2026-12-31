# frozen_string_literal: true

require "spec_helper"
require "open3"
require "rbconfig"
require "stringio"
require "tmpdir"

# The `kaleidl` command line (exe/kaleidl, Kaleidl::CLI): the same labels
# as the engine, the label manifest, verification, the compiled-profile
# cache, canonical LML, profile and document lint, profile diff, the
# convention profile library, and the version — in-process and through
# the shipped executable.
RSpec.describe Kaleidl::CLI do
  let(:exe) { File.expand_path("../exe/kaleidl", __dir__) }
  let(:lib) { File.expand_path("../lib", __dir__) }
  let(:profile_lml) { File.expand_path("fixtures/iso_iec_label_style.lml", __dir__) }
  let(:spec_lml) { File.expand_path("fixtures/iso_iec_label_style_spec_lml.lml", __dir__) }
  let(:spec_yaml) { File.expand_path("fixtures/iso_iec_label_style_spec_yaml.yaml", __dir__) }

  let(:document_hash) do
    {
      "root" => {
        "type" => "document", "id" => "doc", "context" => "DocumentContext",
        "children" => [
          { "type" => "clause", "id" => "c1", "context" => "ClauseContext",
            "children" => [
              { "type" => "subclause", "id" => "s1" },
              { "type" => "figure", "id" => "f1" },
              { "type" => "note", "id" => "n1" },
            ] },
          { "type" => "clause", "id" => "c2", "context" => "ClauseContext",
            "children" => [
              { "type" => "figure", "id" => "f2" },
              { "type" => "note", "id" => "n2" },
              { "type" => "note", "id" => "n3" },
            ] },
          { "type" => "annex", "id" => "ax1", "context" => "AnnexContext",
            "children" => [
              { "type" => "clause", "id" => "ax1c1", "context" => "AnnexClauseContext" },
            ] },
        ],
      },
    }
  end

  let(:expected_manifest) do
    {
      "c1" => { "assignment" => "Clause 1", "reference" => "Clause 1",
                "hierarchical" => "1", "sequence_value" => "1", "position" => 1,
                "labeller_id" => "clause_labeller", "anchor" => nil },
      "s1" => { "assignment" => "1.1", "reference" => "1.1",
                "hierarchical" => "1.1", "sequence_value" => "1", "position" => 1,
                "labeller_id" => "subclause_labeller", "anchor" => nil },
      "f1" => { "assignment" => "Figure 1", "reference" => "Figure 1",
                "hierarchical" => "1", "sequence_value" => "1", "position" => 1,
                "labeller_id" => "figure_labeller", "anchor" => nil },
      "n1" => { "assignment" => "NOTE", "reference" => "Clause 1, NOTE",
                "hierarchical" => "1", "sequence_value" => "1", "position" => 1,
                "labeller_id" => "note_labeller", "anchor" => nil },
      "c2" => { "assignment" => "Clause 2", "reference" => "Clause 2",
                "hierarchical" => "2", "sequence_value" => "2", "position" => 2,
                "labeller_id" => "clause_labeller", "anchor" => nil },
      "f2" => { "assignment" => "Figure 2", "reference" => "Figure 2",
                "hierarchical" => "2", "sequence_value" => "2", "position" => 2,
                "labeller_id" => "figure_labeller", "anchor" => nil },
      "n2" => { "assignment" => "NOTE 1", "reference" => "Clause 2, NOTE 1",
                "hierarchical" => "1", "sequence_value" => "1", "position" => 1,
                "labeller_id" => "note_labeller", "anchor" => nil },
      "n3" => { "assignment" => "NOTE 2", "reference" => "Clause 2, NOTE 2",
                "hierarchical" => "2", "sequence_value" => "2", "position" => 2,
                "labeller_id" => "note_labeller", "anchor" => nil },
      "ax1" => { "assignment" => "Annex A", "reference" => "Annex A",
                 "hierarchical" => "A", "sequence_value" => "A", "position" => 1,
                 "labeller_id" => "annex_labeller", "anchor" => nil },
      "ax1c1" => { "assignment" => "A.1", "reference" => "A.1",
                   "hierarchical" => "A.1", "sequence_value" => "1", "position" => 1,
                   "labeller_id" => "annex_clause_labeller", "anchor" => nil },
    }
  end

  let(:expected) do
    expected_manifest.transform_values { |entry| entry.slice("assignment", "reference") }
  end

  let(:document) { file_with(document_hash, ".json") }

  # [status, stdout, stderr] of an in-process run.
  def run_cli(*argv)
    out, err = capture_run { described_class.run(argv) }
    [capture_status, out, err]
  end

  def capture_status
    @status
  end

  def capture_run
    @status = nil
    out, err = StringIO.new, StringIO.new
    old_out, old_err = $stdout, $stderr
    $stdout, $stderr = out, err
    @status = yield
    [out.string, err.string]
  ensure
    $stdout, $stderr = old_out, old_err
  end

  def file_with(object, suffix)
    file = File.join(Dir.mktmpdir, "case#{suffix}")
    File.write(file, object.is_a?(String) ? object : JSON.generate(object))
    file
  end

  # The non-empty element ids of a document tree, depth-first in document
  # order — the order the manifest format keys its entries by.
  def document_ids(node)
    ids = node["id"].to_s.empty? ? [] : [node["id"]]
    (node["children"] || []).each { |child| ids.concat(document_ids(child)) }
    ids
  end

  def altered_labels
    Marshal.load(Marshal.dump(expected))
  end

  describe "label" do
    it "prints the document's labels keyed by element id, as JSON" do
      status, output, = run_cli("label", profile_lml, document)
      expect(status).to eq(0)
      expect(JSON.parse(output)).to eq(expected)
    end

    it "takes the LML and YAML realizations of the same profile to the same labels" do
      status_lml, output_lml, = run_cli("label", spec_lml, document)
      status_yaml, output_yaml, = run_cli("label", spec_yaml, document)
      expect(status_lml).to eq(0)
      expect(status_yaml).to eq(0)
      expect(JSON.parse(output_yaml)).to eq(JSON.parse(output_lml))
      expect(JSON.parse(output_lml)["c1"]).to eq(
        "assignment" => "1", "reference" => "Clause 1"
      )
    end

    it "prints id, assignment and reference per line with --format text" do
      status, output, = run_cli("label", profile_lml, document, "--format", "text")
      expect(status).to eq(0)
      rows = output.lines.map { |line| line.chomp.split("\t") }
      expect(rows.to_h { |id, assignment, _| [id, assignment] })
        .to eq(expected.transform_values { |label| label["assignment"] })
      expect(rows.to_h { |id, _, reference| [id, reference] })
        .to eq(expected.transform_values { |label| label["reference"] })
    end

    it "prints every label's provenance with --format manifest, in document order" do
      status, output, = run_cli("label", profile_lml, document, "--format", "manifest")
      expect(status).to eq(0)
      manifest = JSON.parse(output)
      root = document_hash["root"]
      expect(manifest.keys).to eq(document_ids(root).select { |id| expected.key?(id) })
      manifest.each do |id, entry|
        expect(entry.keys).to eq(%w[assignment reference hierarchical sequence_value position labeller_id anchor])
        expect(entry["assignment"]).to eq(expected[id]["assignment"])
        expect(entry["reference"]).to eq(expected[id]["reference"])
      end
      expect(manifest["c1"]).to include("hierarchical" => "1", "sequence_value" => "1",
        "position" => 1, "labeller_id" => "clause_labeller", "anchor" => nil)
      expect(manifest["s1"]).to include("hierarchical" => "1.1", "position" => 1)
      expect(manifest["f1"]).to include("hierarchical" => "1", "sequence_value" => "1",
        "position" => 1, "labeller_id" => "figure_labeller")
      expect(manifest["n1"]).to include("reference" => "Clause 1, NOTE",
        "labeller_id" => "note_labeller")
    end

    it "prints the JSON-LD label manifest with --format jsonld" do
      status, output, = run_cli("label", profile_lml, document, "--format", "jsonld")
      expect(status).to eq(0)
      expect(output).to end_with("\n")
      jsonld = JSON.parse(output)
      expect(jsonld.keys).to eq(%w[@context @type schema labels])
      expect(jsonld["@type"]).to eq("LabelManifest")
      expect(jsonld["schema"]).to eq("kaleidl-label-manifest-jsonld/1")
      expect(jsonld["@context"]).to eq(
        "@vocab" => "https://www.kaleidl.org/ns#",
        "labels" => { "@container" => "@list" }
      )
      expect(jsonld["labels"].map { |entry| entry["element"] })
        .to eq(document_ids(document_hash["root"]).select { |id| expected.key?(id) })
      jsonld["labels"].each do |entry|
        expect(entry.keys).to eq(%w[@type element assignment reference hierarchical sequence_value position labeller_id anchor])
        expect(entry["@type"]).to eq("ElementLabel")
        expect(entry["assignment"]).to eq(expected[entry["element"]]["assignment"])
        expect(entry["reference"]).to eq(expected[entry["element"]]["reference"])
      end
      expect(jsonld["labels"].first).to eq(
        "@type" => "ElementLabel", "element" => "c1",
        "assignment" => "Clause 1", "reference" => "Clause 1",
        "hierarchical" => "1", "sequence_value" => "1", "position" => 1,
        "labeller_id" => "clause_labeller", "anchor" => nil
      )
      result = Kaleidl::Runtime::Engine.new(Kaleidl.load_profile(profile_lml))
        .label(Kaleidl::CLI.build_element(document_hash["root"]))
      expect(output).to eq(result.manifest_jsonld_json)
    end

    it "applies a host label catalog (--catalog)" do
      catalog = file_with({ "clause" => "Article" }, ".json")
      status, output, = run_cli("label", profile_lml, document, "--catalog", catalog)
      expect(status).to eq(0)
      labels = JSON.parse(output)
      expect(labels["c1"]).to eq("assignment" => "Article 1", "reference" => "Article 1")
      expect(labels["n1"]).to eq("assignment" => "NOTE", "reference" => "Article 1, NOTE")
      expect(labels["n2"]).to eq("assignment" => "NOTE 1", "reference" => "Article 2, NOTE 1")
      expect(labels["ax1c1"]).to eq("assignment" => "A.1", "reference" => "A.1")
    end

    it "labels from a compiled profile identically to the source" do
      status, output, = run_cli("compile", profile_lml)
      expect(status).to eq(0)
      compiled = file_with(output, ".kaleidl.json")

      status, labels, = run_cli("label", "--compiled", compiled, document)
      expect(status).to eq(0)
      expect(JSON.parse(labels)).to eq(expected)
    end

    it "refuses a compiled profile with a foreign schema tag, with exit 1" do
      foreign = file_with({ "schema" => "kaleidl-profile-compiled/2", "instances" => [] }, ".json")
      status, _, err = run_cli("label", "--compiled", foreign, document)
      expect(status).to eq(1)
      expect(err).to include("unsupported compiled profile schema")
    end

    it "refuses a document whose element has no type, with exit 1" do
      status, _, err = run_cli("label", profile_lml, file_with({ "children" => [] }, ".json"))
      expect(status).to eq(1)
      expect(err).to include("a document element is a JSON object with a type")
    end

    it "is a usage error without a document" do
      status, _, err = run_cli("label", profile_lml)
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl label")
    end
  end

  describe "label-report" do
    let(:report_profile_lml) do
      <<~LML
        instance ReportStyle < LabelStyle {
          name = "Report"
          labellers = [ClauseLabeller, CitationLabeller]
          contexts = [DocumentContext]
          templates = [ClauseTemplate, CitationTemplate]
          sequences = [DecimalNumericSequence]
        }

        LabelContext "DocumentContext" { name = "document" }

        LabelTemplate "ClauseTemplate" { pattern = "%n" }

        LabelTemplate "CitationTemplate" { pattern = "see %target" }

        Labeller "ClauseLabeller" {
          id = "clause_labeller"
          sequence = ref:(DecimalNumericSequence)
          context = ref:(DocumentContext)
          type = "clause"
          template = ref:(ClauseTemplate)
        }

        Labeller "CitationLabeller" {
          id = "citation_labeller"
          context = ref:(DocumentContext)
          type = "citation"
          template = ref:(CitationTemplate)
        }
      LML
    end

    let(:report_profile) { file_with(report_profile_lml, ".lml") }

    let(:report_document_hash) do
      {
        "root" => {
          "type" => "document", "id" => "doc", "context" => "DocumentContext",
          "children" => [
            { "type" => "clause", "id" => "c1" },
            { "type" => "citation", "id" => "r_good", "target" => "c1" },
            { "type" => "citation", "id" => "r_no_target" },
            { "type" => "citation", "id" => "r_dangling", "target" => "ghost" },
          ],
        },
      }
    end

    let(:report_document) { file_with(report_document_hash, ".json") }

    let(:expected_report) do
      {
        "labels" => {
          "c1" => { "assignment" => "1", "reference" => "1" },
          "r_good" => { "assignment" => "see 1", "reference" => "see 1" },
        },
        "anchors" => {},
        "errors" => [
          {
            "element" => "r_no_target",
            "code" => "KALEIDL_RESOLUTION_ERROR",
            "message" => 'template "see %target" uses %target but the element has no target',
          },
          {
            "element" => "r_dangling",
            "code" => "KALEIDL_RESOLUTION_ERROR",
            "message" => 'target reference names no labeled element: "ghost"',
          },
        ],
      }
    end

    # The testsuite checkout that carries the label-report vector pair,
    # or nil.
    def testsuite_dir
      candidates = [
        ENV.fetch("KALEIDL_TESTSUITE", nil),
        File.expand_path("../../../kaleidl-testsuite", __dir__),
        File.expand_path("../../kaleidl-testsuite", __dir__),
      ].compact
      candidates.find do |dir|
        File.exist?(File.join(dir, "vectors", "expected", "label-report.json"))
      end
    end

    it "prints the report as pretty JSON with a trailing newline" do
      status, output, = run_cli("label-report", report_profile, report_document)
      expect(status).to eq(0)
      expect(output).to eq("#{JSON.pretty_generate(expected_report)}\n")
      expect(output).to end_with("\n")
    end

    it "accepts a bare document element as well as {root: element}" do
      bare = file_with(report_document_hash["root"], ".json")
      status, output, = run_cli("label-report", report_profile, bare)
      expect(status).to eq(0)
      expect(JSON.parse(output)).to eq(expected_report)
    end

    it "prints the same report from a compiled profile" do
      status, compiled, = run_cli("compile", report_profile)
      expect(status).to eq(0)
      status, source_output, = run_cli("label-report", report_profile, report_document)
      expect(status).to eq(0)
      status, compiled_output, = run_cli(
        "label-report", "--compiled", file_with(compiled, ".kaleidl.json"), report_document
      )
      expect(status).to eq(0)
      expect(compiled_output).to eq(source_output)
    end

    it "applies a host label catalog (--catalog)" do
      catalog = file_with({ "clause" => "Article" }, ".json")
      status, output, = run_cli("label-report", profile_lml, document, "--catalog", catalog)
      expect(status).to eq(0)
      report = JSON.parse(output)
      expect(report["labels"]["c1"]).to eq(
        "assignment" => "Article 1", "reference" => "Article 1",
      )
      expect(report["labels"]["n2"]).to eq(
        "assignment" => "NOTE 1", "reference" => "Article 2, NOTE 1",
      )
      expect(report["errors"]).to eq([])
    end

    it "prints one line per labeled element then one line per error with --format text" do
      status, output, = run_cli(
        "label-report", report_profile, report_document, "--format", "text"
      )
      expect(status).to eq(0)
      rows = output.lines.map { |line| line.chomp.split("\t", -1) }
      expect(rows[0]).to eq(["c1", "1", "1", ""])
      expect(rows[1]).to eq(["r_good", "see 1", "see 1", ""])
      no_target = ["error", "r_no_target", "KALEIDL_RESOLUTION_ERROR",
                   'template "see %target" uses %target but the element has no target']
      dangling = ["error", "r_dangling", "KALEIDL_RESOLUTION_ERROR",
                  'target reference names no labeled element: "ghost"']
      expect(rows[2]).to eq(no_target)
      expect(rows[3]).to eq(dangling)
      expect(rows.size).to eq(4)
    end

    it "reproduces the testsuite label-report vector exactly" do
      suite = testsuite_dir
      skip "testsuite checkout not present (set KALEIDL_TESTSUITE)" unless suite

      profile = File.join(suite, "vectors", "profiles", "anchors_label_style.lml")
      doc = File.join(suite, "vectors", "documents", "label-report-tree.json")
      expected_text = File.read(File.join(suite, "vectors", "expected", "label-report.json"))

      status, output, = run_cli("label-report", profile, doc)
      expect(status).to eq(0)
      expect(JSON.parse(output)).to eq(JSON.parse(expected_text))
      expect(output).to eq(expected_text)

      status, text, = run_cli("label-report", profile, doc, "--format", "text")
      expect(status).to eq(0)
      lines = text.lines.map { |line| line.chomp.split("\t", -1) }
      expect(lines.size).to eq(6)
      expect(lines.first(4).map(&:first)).to eq(%w[c1 n1 r_good c2])
      expect(lines.last(2).map(&:first)).to eq(%w[error error])
      expect(lines.last(2).map { |row| row[1] }).to eq(%w[r_no_target r_dangling])
    end

    it "is a usage error without PROFILE DOCUMENT or with an invalid format" do
      status, _, err = run_cli("label-report", report_profile)
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl label-report")

      status, _, err = run_cli("label-report", report_profile, report_document, "--format", "xml")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl label-report")
    end

    it "exits 1 on a missing profile or document or an unreadable profile" do
      status, _, err = run_cli("label-report", "/nonexistent/profile.lml", report_document)
      expect(status).to eq(1)
      expect(err).to include("kaleidl: ")

      status, _, err = run_cli("label-report", report_profile, "/nonexistent/document.json")
      expect(status).to eq(1)
      expect(err).to include("kaleidl: ")

      status, _, err = run_cli("label-report", file_with("not a profile", ".lml"), report_document)
      expect(status).to eq(1)
      expect(err).to include("kaleidl: ")
    end
  end

  describe "verify" do
    it "passes when every carried label is what the profile produces" do
      status, output, = run_cli("verify", profile_lml, document, "--labels", file_with(expected, ".json"))
      expect(status).to eq(0)
      expect(output).to eq("ok\t#{expected.size} labels\n")
    end

    it "catches a deliberately altered label: id, found, expected and provenance, exit 1" do
      altered = altered_labels
      altered["s1"]["assignment"] = "1.99"
      status, output, = run_cli("verify", profile_lml, document, "--labels", file_with(altered, ".json"))
      expect(status).to eq(1)
      rows = output.lines.map { |line| line.chomp.split("\t") }
      expect(rows[0]).to eq(
        ["changed", "s1", "found=1.99", "expected=1.1", "found_reference=1.1", "expected_reference=1.1",
         "labeller=subclause_labeller", "hierarchical=1.1", "sequence_value=1", "position=1"]
      )
      expect(rows.last).to eq(["drift", "1 of #{expected.size} labels"])
    end

    it "catches an altered reference form" do
      altered = altered_labels
      altered["n1"]["reference"] = "Clause 9, NOTE"
      status, output, = run_cli("verify", profile_lml, document, "--labels", file_with(altered, ".json"))
      expect(status).to eq(1)
      expect(output).to include("changed\tn1\tfound=NOTE\texpected=NOTE\tfound_reference=Clause 9, NOTE\t")
    end

    it "reports a label the profile gives but the document does not carry as missing" do
      altered = altered_labels
      altered.delete("f1")
      status, output, = run_cli("verify", profile_lml, document, "--labels", file_with(altered, ".json"))
      expect(status).to eq(1)
      expect(output).to include("missing\tf1\tfound=\texpected=Figure 1\tfound_reference=\t")
      expect(output).to include("labeller=figure_labeller")
    end

    it "reports a carried label the profile does not give as unexpected" do
      altered = altered_labels.merge("doc" => "0")
      status, output, = run_cli("verify", profile_lml, document, "--labels", file_with(altered, ".json"))
      expect(status).to eq(1)
      expect(output).to include("unexpected\tdoc\tfound=0\texpected=")
    end

    it "reads the labels carried on the tree elements (label, kaleidl-assignment/kaleidl-reference)" do
      tree = Marshal.load(Marshal.dump(document_hash))
      attach = lambda do |node|
        label = expected[node["id"]]
        if node["id"] == "s1"
          node["kaleidl-assignment"] = label["assignment"]
          node["kaleidl-reference"] = label["reference"]
        elsif label
          node["label"] = label["assignment"]
        end
        (node["children"] || []).each { |child| attach.call(child) }
      end
      attach.call(tree["root"])
      status, output, = run_cli("verify", profile_lml, file_with(tree, ".json"))
      expect(status).to eq(0)
      expect(output).to eq("ok\t#{expected.size} labels\n")
    end

    it "prints a machine report with --format json" do
      altered = altered_labels
      altered["s1"]["assignment"] = "1.99"
      status, output, = run_cli(
        "verify", profile_lml, document, "--labels", file_with(altered, ".json"), "--format", "json"
      )
      expect(status).to eq(1)
      report = JSON.parse(output)
      expect(report).to include("ok" => false, "checked" => expected.size)
      expect(report["drift"]).to contain_exactly(
        a_hash_including(
          "id" => "s1", "kind" => "changed",
          "found" => { "assignment" => "1.99", "reference" => "1.1" },
          "expected" => { "assignment" => "1.1", "reference" => "1.1" },
          "provenance" => a_hash_including("labeller_id" => "subclause_labeller", "hierarchical" => "1.1")
        )
      )
    end

    it "verifies against a compiled profile identically" do
      _, compiled, = run_cli("compile", profile_lml)
      status, output, = run_cli("verify", "--compiled", file_with(compiled, ".json"), document,
                                "--labels", file_with(expected, ".json"))
      expect(status).to eq(0)
      expect(output).to eq("ok\t#{expected.size} labels\n")
    end

    it "exits 1 when the document carries no labels at all, saying why" do
      status, _, err = run_cli("verify", profile_lml, document)
      expect(status).to eq(1)
      expect(err).to include("no labels found in #{document}")
    end

    it "is a usage error without a document" do
      status, _, err = run_cli("verify", profile_lml)
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl verify")
    end
  end

  describe "compile" do
    it "prints the compiled-profile envelope of an LML profile, which reloads to the same profile" do
      status, output, = run_cli("compile", profile_lml)
      expect(status).to eq(0)
      expect(output.end_with?("\n")).to be(true)
      expect(JSON.parse(output)["schema"]).to eq(Kaleidl::COMPILED_PROFILE_SCHEMA)
      expect(Kaleidl.load_profile_compiled(output)).to eq(Kaleidl.load_profile(profile_lml))
    end

    it "writes the file it is given and says where" do
      out = File.join(Dir.mktmpdir, "iso.kaleidl.json")
      status, output, = run_cli("compile", profile_lml, out)
      expect(status).to eq(0)
      expect(output).to match(%r{\A#{Regexp.escape(out)}\t\d+ bytes\tkaleidl-profile-compiled/1\n})
      expect(Kaleidl.load_profile_compiled(File.read(out))).to eq(Kaleidl.load_profile(profile_lml))
    end

    it "is a usage error without a profile" do
      status, _, err = run_cli("compile")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl compile")
    end
  end

  describe "to-lml" do
    it "prints the canonical LML of a YAML realization, which round-trips" do
      status, output, = run_cli("to-lml", spec_yaml)
      expect(status).to eq(0)
      expect(output.end_with?("\n")).to be(true)
      expect(Kaleidl.load_lml(output).to_lml).to eq(output)
      expect(output).to eq(Kaleidl.load_profile(spec_yaml).to_lml)
    end

    it "is a usage error without a profile" do
      status, _, err = run_cli("to-lml")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl to-lml")
    end
  end

  describe "validate" do
    it "reports each profile and exits 0" do
      status, output, = run_cli("validate", spec_yaml, profile_lml)
      expect(status).to eq(0)
      expect(output.lines.size).to eq(2)
      expect(output).to match(/^ok\t#{Regexp.escape(spec_yaml)}\t\d+ instances$/)
    end

    it "exits 1 on a profile that fails to load, after validating the rest" do
      broken = file_with({ "schema" => "not-a-schema", "instances" => [] }, ".yaml")
      status, output, err = run_cli("validate", broken, profile_lml)
      expect(status).to eq(1)
      expect(err).to include("kaleidl: #{broken}: ")
      expect(output).to match(/^ok\t#{Regexp.escape(profile_lml)}\t\d+ instances$/)
    end
  end

  describe "lint" do
    let(:smelly) do
      file_with(<<~YAML, ".yaml")
        schema: mn112/1
        instances:
        - name: Style
          type: LabelStyle
          properties:
            name: "Lint style"
            contexts: [ref: DocContext]
            labellers: ["id:clause_labeller"]
        - name: DocContext
          type: LabelContext
          properties: { name: doc }
        - name: EmptyContext
          type: LabelContext
          properties: { name: empty }
        - name: clause_labeller
          type: Labeller
          properties:
            id: clause_labeller
            context: {ref: DocContext}
            type: clause
            sequence: {ref: DecimalNumericSequence}
            template: [ref: ClauseTemplate]
        - name: other_labeller
          type: Labeller
          properties:
            id: clause_labeller
            context: {ref: DocContext}
            type: subclause
            sequence: {ref: DecimalNumericSequence}
            template: [ref: ClauseTemplate]
        - name: dead_labeller
          type: Labeller
          properties: { id: dead, context: {ref: DocContext}, type: figure }
        - name: ClauseTemplate
          type: LabelTemplate
          properties: { pattern: "%n" }
        - name: DecimalNumericSequence
          type: NumericSequence
          properties: { format: decimal }
      YAML
    end

    let(:warnings_only) do
      file_with(<<~YAML, ".yaml")
        schema: mn112/1
        instances:
        - name: Style
          type: LabelStyle
          properties:
            name: "Warn style"
            contexts: [ref: DocContext, ref: EmptyContext]
            labellers: ["id:clause_labeller"]
        - name: DocContext
          type: LabelContext
          properties: { name: doc }
        - name: EmptyContext
          type: LabelContext
          properties: { name: empty }
        - name: clause_labeller
          type: Labeller
          properties:
            id: clause_labeller
            context: {ref: DocContext}
            type: clause
            sequence: {ref: DecimalNumericSequence}
            template: [ref: ClauseTemplate]
        - name: ClauseTemplate
          type: LabelTemplate
          properties: { pattern: "%n" }
      YAML
    end

    it "reports a clean profile and exits 0" do
      status, output, = run_cli("lint", profile_lml)
      expect(status).to eq(0)
      expect(output).to eq("#{profile_lml}\tok\t0 findings\n")
    end

    it "prints one finding per line and exits 0 when only warnings are found" do
      status, output, = run_cli("lint", warnings_only)
      expect(status).to eq(0)
      expect(output).to include("#{warnings_only}\twarning\tcontext_without_labeller\tEmptyContext\t")
    end

    it "reports every check in JSON and exits 1 on an error finding" do
      status, output, = run_cli("lint", smelly, "--format", "json")
      expect(status).to eq(1)
      findings = JSON.parse(output)[smelly]
      expect(findings.first["severity"]).to eq("error")
      expect(findings.select { |f| f["instance"] == "dead_labeller" }.map { |f| f["code"] })
        .to eq(%w[labeller_without_template unreachable_instance])
      expect(findings.select { |f| f["instance"] == "EmptyContext" }.map { |f| f["code"] })
        .to eq(%w[context_without_labeller unreachable_instance])
      expect(findings.select { |f| f["instance"] == "other_labeller" }.map { |f| f["code"] })
        .to eq(%w[duplicate_labeller_id unreachable_instance])
      expect(findings.select { |f| f["instance"] == "DecimalNumericSequence" }.map { |f| f["code"] })
        .to eq(["sequence_shadows_builtin"])
    end

    it "emits SARIF 2.1.0 JSON with --sarif and exits 1 on an error finding" do
      status, output, = run_cli("lint", smelly, "--sarif")
      expect(status).to eq(1)
      sarif = JSON.parse(output)
      run = sarif["runs"].first
      expect(sarif["version"]).to eq("2.1.0")
      expect(run["results"].length).to eq(Kaleidl.lint(Kaleidl.load_profile(smelly)).length)
      expect(run["results"].map { |result| result["ruleId"] })
        .to include("KALEIDL_LABELLER_WITHOUT_TEMPLATE", "KALEIDL_UNREACHABLE_INSTANCE")
      expect(run["results"].map { |result| result["level"] })
        .to include("error", "warning")

      status_format, output_format, = run_cli("lint", smelly, "--format", "sarif")
      expect(status_format).to eq(1)
      expect(JSON.parse(output_format)).to eq(sarif)
    end

    it "emits a warnings-only SARIF run and exits 0 when no finding is an error" do
      status, output, = run_cli("lint", warnings_only, "--sarif")
      expect(status).to eq(0)
      sarif = JSON.parse(output)
      expect(sarif["version"]).to eq("2.1.0")
      expect(sarif["runs"].first["results"].length).to eq(1)
      expect(sarif["runs"].first["results"].map { |result| result["ruleId"] }.uniq)
        .to eq(["KALEIDL_CONTEXT_WITHOUT_LABELLER"])
    end

    it "is a usage error without a profile" do
      status, _, err = run_cli("lint")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl lint")
    end
  end

  describe "diff" do
    let(:diff_old) do
      <<~YAML
        schema: mn112/1
        instances:
        - name: Style
          type: LabelStyle
          properties:
            name: "Old"
            contexts: [ref: DocContext]
            labellers: [ref: ClauseLabeller, ref: NoteLabeller]
            templates: [ref: ClauseTemplate, ref: ClauseGlobalTemplate, ref: NoteTemplate]
        - name: DocContext
          type: LabelContext
          properties: { name: document }
        - name: ClauseLabeller
          type: Labeller
          properties:
            id: clause_labeller
            context: {ref: DocContext}
            type: clause
            sequence: {ref: DecimalNumericSequence}
            template: [ref: ClauseTemplate]
            global_template: [ref: ClauseGlobalTemplate]
            anchor: "a-%h"
        - name: NoteLabeller
          type: Labeller
          properties:
            id: note_labeller
            context: {ref: DocContext}
            type: note
            template: [ref: NoteTemplate]
            anchor: "old-note"
        - name: ClauseTemplate
          type: LabelTemplate
          properties: { pattern: "%n" }
        - name: ClauseGlobalTemplate
          type: LabelTemplate
          properties: { pattern: "Clause %n" }
        - name: NoteTemplate
          type: LabelTemplate
          properties: { pattern: "NOTE" }
      YAML
    end

    let(:diff_new) do
      <<~YAML
        schema: mn112/1
        instances:
        - name: Style
          type: LabelStyle
          properties:
            name: "New"
            contexts: [ref: DocContext]
            labellers: [ref: ClauseLabeller, ref: FigureLabeller]
            templates: [ref: ClauseTemplate, ref: ClauseGlobalTemplate, ref: FigureGlobalTemplate]
        - name: DocContext
          type: LabelContext
          properties: { name: document }
        - name: ClauseLabeller
          type: Labeller
          properties:
            id: clause_labeller
            context: {ref: DocContext}
            type: clause
            sequence: {ref: AlphaUpperNumericSequence}
            template: [ref: ClauseTemplate]
            global_template: [ref: ClauseGlobalTemplate]
            anchor: "b-%h"
        - name: FigureLabeller
          type: Labeller
          properties:
            id: fig_labeller
            context: {ref: DocContext}
            type: figure
            sequence: {ref: DecimalNumericSequence}
            template: [ref: ClauseTemplate]
            global_template: [ref: FigureGlobalTemplate]
            anchor: "b-fig"
        - name: ClauseTemplate
          type: LabelTemplate
          properties: { pattern: "%n" }
        - name: ClauseGlobalTemplate
          type: LabelTemplate
          properties: { pattern: "Section %n" }
        - name: FigureGlobalTemplate
          type: LabelTemplate
          properties: { pattern: "Figure %n" }
      YAML
    end

    let(:diff_document) do
      {
        "root" => {
          "type" => "document", "id" => "doc", "context" => "DocContext",
          "children" => [
            { "type" => "clause", "id" => "c1" },
            { "type" => "note", "id" => "n1" },
            { "type" => "figure", "id" => "f1" },
            { "type" => "clause", "id" => "c2" },
          ],
        },
      }
    end

    it "reports every differing field in document then old-only order, as JSON" do
      old_file = file_with(diff_old, ".yaml")
      new_file = file_with(diff_new, ".yaml")
      doc_file = file_with(diff_document, ".json")

      status, output, = run_cli("diff", old_file, new_file, doc_file, "--format", "json")

      expect(status).to eq(0)
      changes = JSON.parse(output)["changes"]
      expect(changes.map { |change| [change["element"], change["field"]] }).to eq([
        %w[c1 assignment], %w[c1 reference], %w[c1 hierarchical], %w[c1 anchor],
        %w[f1 assignment], %w[f1 reference], %w[f1 hierarchical], %w[f1 anchor],
        %w[c2 assignment], %w[c2 reference], %w[c2 hierarchical], %w[c2 anchor],
        %w[n1 assignment], %w[n1 reference], %w[n1 anchor]
      ])
      expect(changes[0]).to eq(
        "element" => "c1", "field" => "assignment", "old" => "1", "new" => "A"
      )
      expect(changes[1]).to eq(
        "element" => "c1", "field" => "reference", "old" => "Clause 1", "new" => "Section A"
      )
      expect(changes[2]).to eq(
        "element" => "c1", "field" => "hierarchical", "old" => "1", "new" => "A"
      )
      expect(changes[3]).to eq(
        "element" => "c1", "field" => "anchor", "old" => "a-1", "new" => "b-A"
      )
      expect(changes[4]).to eq(
        "element" => "f1", "field" => "assignment", "old" => nil, "new" => "1"
      )
      expect(changes[7]).to eq(
        "element" => "f1", "field" => "anchor", "old" => nil, "new" => "b-fig"
      )
      expect(changes[12]).to eq(
        "element" => "n1", "field" => "assignment", "old" => "NOTE", "new" => nil
      )
      expect(changes[13]).to eq(
        "element" => "n1", "field" => "reference", "old" => "NOTE", "new" => nil
      )
      expect(changes[14]).to eq(
        "element" => "n1", "field" => "anchor", "old" => "old-note", "new" => nil
      )
      expect(output).to start_with(
        '{"changes":[{"element":"c1","field":"assignment","old":"1","new":"A"},'
      )
    end

    it "prints one tab-separated line per change, empty for null" do
      old_file = file_with(diff_old, ".yaml")
      new_file = file_with(diff_new, ".yaml")
      doc_file = file_with(diff_document, ".json")

      status, output, = run_cli("diff", old_file, new_file, doc_file)

      expect(status).to eq(0)
      lines = output.lines.map(&:chomp)
      expect(lines.size).to eq(15)
      expect(lines[0]).to eq("c1\tassignment\t1\tA")
      expect(lines[4]).to eq("f1\tassignment\t\t1")
      expect(lines[12]).to eq("n1\tassignment\tNOTE\t")
      expect(lines[14]).to eq("n1\tanchor\told-note\t")
    end

    it "has no changes for a profile against itself" do
      doc_file = file_with(diff_document, ".json")

      status, output, = run_cli("diff", profile_lml, profile_lml, doc_file, "--format", "json")
      expect(status).to eq(0)
      expect(JSON.parse(output)).to eq("changes" => [])

      status, output, = run_cli("diff", profile_lml, profile_lml, doc_file)
      expect(status).to eq(0)
      expect(output).to eq("")
    end

    it "is a usage error without a document" do
      status, _, err = run_cli("diff", profile_lml, profile_lml)
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl diff")
    end

    it "rejects an unknown format with exit 1" do
      doc_file = file_with(diff_document, ".json")
      status, _, err = run_cli("diff", profile_lml, profile_lml, doc_file, "--format", "yaml")
      expect(status).to eq(1)
      expect(err).to include("invalid argument: --format yaml")
    end
  end

  describe "lint-document" do
    let(:document_with_findings) do
      {
        "root" => {
          "type" => "document", "id" => "doc",
          "children" => [
            { "type" => "clause", "id" => "loop", "target" => "loop" },
            { "type" => "clause", "id" => "c1", "target" => "ghost" },
            { "type" => "note", "id" => "" },
            { "type" => "clause", "id" => "dup" },
            { "type" => "note", "id" => "dup" },
          ],
        },
      }
    end

    it "prints one finding per line with --format text" do
      path = file_with(document_with_findings, ".json")

      status, output, = run_cli("lint-document", path)

      expect(status).to eq(0)
      expect(output.lines.map(&:chomp)).to eq([
        "self_target\terror\tloop\tElement 'loop' targets itself.",
        "dangling_target\terror\tc1\tElement 'c1' targets unknown element id 'ghost'.",
        "missing_element_id\twarning\t\tElement of type 'note' has no id.",
        "duplicate_element_id\terror\tdup\tElement id 'dup' is used by more than one element."
      ])
    end

    it "prints the findings as a JSON array with --format json" do
      path = file_with(document_with_findings, ".json")

      status, output, = run_cli("lint-document", path, "--format", "json")

      expect(status).to eq(0)
      findings = JSON.parse(output)
      expect(findings.size).to eq(4)
      expect(findings[0]).to eq(
        "code" => "self_target", "severity" => "error",
        "element" => "loop", "message" => "Element 'loop' targets itself."
      )
      expect(findings[2]).to eq(
        "code" => "missing_element_id", "severity" => "warning",
        "element" => nil, "message" => "Element of type 'note' has no id."
      )
    end

    it "prints SARIF 2.1.0 JSON with --format sarif" do
      path = file_with(document_with_findings, ".json")

      status, output, = run_cli("lint-document", path, "--format", "sarif")

      expect(status).to eq(0)
      sarif = JSON.parse(output)
      expect(sarif["version"]).to eq("2.1.0")
      expect(sarif.dig("runs", 0, "tool", "driver", "name")).to eq("precono")
      rule_ids = sarif.dig("runs", 0, "tool", "driver", "rules").map { |rule| rule["id"] }
      expect(rule_ids).to include(
        "KALEIDL_SELF_TARGET", "KALEIDL_DANGLING_TARGET",
        "KALEIDL_MISSING_ELEMENT_ID", "KALEIDL_DUPLICATE_ELEMENT_ID"
      )
      results = sarif.dig("runs", 0, "results")
      expect(results.size).to eq(4)
      expect(results.map { |result| result["ruleId"] }).to eq([
        "KALEIDL_SELF_TARGET", "KALEIDL_DANGLING_TARGET",
        "KALEIDL_MISSING_ELEMENT_ID", "KALEIDL_DUPLICATE_ELEMENT_ID"
      ])
    end

    it "prints nothing for a clean document and still exits 0" do
      status, output, = run_cli("lint-document", document)
      expect(status).to eq(0)
      expect(output).to eq("")

      status, output, = run_cli("lint-document", document, "--format", "json")
      expect(status).to eq(0)
      expect(JSON.parse(output)).to eq([])
    end

    it "is a usage error without a document" do
      status, _, err = run_cli("lint-document")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl lint-document")
    end
  end

  describe "anchors in manifest and verify" do
    let(:anchor_profile) do
      file_with(<<~YAML, ".yaml")
        schema: mn112/1
        instances:
        - name: Style
          type: LabelStyle
          properties:
            name: "Anchors"
            contexts: [ref: DocContext]
            labellers: [ref: ClauseLabeller]
            templates: [ref: ClauseTemplate, ref: ClauseGlobalTemplate]
        - name: DocContext
          type: LabelContext
          properties: { name: document }
        - name: ClauseLabeller
          type: Labeller
          properties:
            id: clause_labeller
            context: {ref: DocContext}
            type: clause
            sequence: {ref: DecimalNumericSequence}
            template: [ref: ClauseTemplate]
            global_template: [ref: ClauseGlobalTemplate]
            anchor: "clause-%h"
        - name: ClauseTemplate
          type: LabelTemplate
          properties: { pattern: "%n" }
        - name: ClauseGlobalTemplate
          type: LabelTemplate
          properties: { pattern: "Clause %n" }
      YAML
    end
    let(:anchor_document) do
      file_with({
        "root" => {
          "type" => "document", "id" => "doc", "context" => "DocContext",
          "children" => [
            { "type" => "clause", "id" => "c1" },
            { "type" => "clause", "id" => "c2" },
          ],
        },
      }, ".json")
    end

    it "includes anchor in label --format manifest" do
      status, output, = run_cli("label", anchor_profile, anchor_document, "--format", "manifest")
      expect(status).to eq(0)
      manifest = JSON.parse(output)
      expect(manifest["c1"]["anchor"]).to eq("clause-1")
      expect(manifest["c2"]["anchor"]).to eq("clause-2")
      expect(manifest["c1"]["assignment"]).to eq("1")
      expect(manifest["c2"]["reference"]).to eq("Clause 2")
    end

    it "keeps the plain label map to its two forms" do
      status, output, = run_cli("label", anchor_profile, anchor_document)
      expect(status).to eq(0)
      expect(JSON.parse(output)).to eq(
        "c1" => { "assignment" => "1", "reference" => "Clause 1" },
        "c2" => { "assignment" => "2", "reference" => "Clause 2" }
      )
    end

    it "carries anchor in verify provenance when the profile assigns one" do
      altered = { "c1" => { "assignment" => "9", "reference" => "Clause 9" } }
      status, output, = run_cli(
        "verify", anchor_profile, anchor_document,
        "--labels", file_with(altered, ".json"), "--format", "json"
      )
      expect(status).to eq(1)
      entry = JSON.parse(output)["drift"].find { |row| row["id"] == "c1" }
      expect(entry["provenance"]).to include(
        "hierarchical" => "1", "labeller_id" => "clause_labeller", "anchor" => "clause-1"
      )

      status, output, = run_cli(
        "verify", anchor_profile, anchor_document,
        "--labels", file_with(altered, ".json")
      )
      expect(status).to eq(1)
      expect(output).to include("\tanchor=clause-1\n")
    end

    it "omits anchor from verify provenance when the profile assigns none" do
      altered = altered_labels
      altered["s1"]["assignment"] = "1.99"
      status, output, = run_cli(
        "verify", profile_lml, document, "--labels", file_with(altered, ".json"), "--format", "json"
      )
      expect(status).to eq(1)
      entry = JSON.parse(output)["drift"].find { |row| row["id"] == "s1" }
      expect(entry["provenance"]).not_to have_key("anchor")
    end
  end

  describe "profile list" do
    let(:conventions) { Kaleidl::Conventions.all }
    let(:flavors) { Kaleidl::Flavors.all }

    def normalised(text)
      text.split.join(" ")
    end

    it "prints one id, title and description line per convention in catalogue order" do
      status, output, = run_cli("profile", "list")
      expect(status).to eq(0)
      rows = output.lines.map { |line| line.chomp.split("\t", 3) }
      expect(rows.map(&:first)).to eq(%w[ietf-rfc ieee-sa legal patents academic book markdown-docs])
      expect(rows).to eq(conventions.map { |c| [c.id, c.title, c.description] })
    end

    it "prints a JSON array of {id, title, description} with --json" do
      status, output, = run_cli("profile", "list", "--json")
      expect(status).to eq(0)
      entries = JSON.parse(output)
      expect(entries).to eq(conventions.map do |c|
        { "id" => c.id, "title" => c.title, "description" => c.description }
      end)
    end

    it "prints the 36 Metanorma flavors with --flavors, one line each, whitespace collapsed" do
      status, output, = run_cli("profile", "list", "--flavors")
      expect(status).to eq(0)
      rows = output.lines.map { |line| line.chomp.split("\t", 3) }
      expect(rows.size).to eq(36)
      expect(rows.map(&:first)).to eq(flavors.map(&:id))
      expect(rows).to eq(flavors.map do |flavor|
        [flavor.id, normalised(flavor.title), normalised(flavor.description)]
      end)
      expect(rows.map(&:size).uniq).to eq([3])
    end

    it "prints the flavors as a JSON array of {id, title, description} with --flavors --json" do
      status, output, = run_cli("profile", "list", "--flavors", "--json")
      expect(status).to eq(0)
      entries = JSON.parse(output)
      expect(entries).to eq(flavors.map do |flavor|
        { "id" => flavor.id, "title" => flavor.title, "description" => flavor.description }
      end)
      expect(entries.map(&:keys)).to all(eq(%w[id title description]))
    end

    it "keeps the conventions unchanged with --conventions and makes the catalogues exclusive" do
      status, default_output, = run_cli("profile", "list")
      expect(status).to eq(0)
      status, conventions_output, = run_cli("profile", "list", "--conventions")
      expect(status).to eq(0)
      expect(conventions_output).to eq(default_output)

      status, _, err = run_cli("profile", "list", "--conventions", "--flavors")
      expect(status).to eq(2)
      expect(err).to include("--conventions and --flavors are mutually exclusive")
    end

    it "exits 2 on a positional argument after --flavors" do
      status, _, err = run_cli("profile", "list", "--flavors", "bipm")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl profile list")
    end

    it "exits 2 without a profile subcommand or on an unknown one" do
      status, _, err = run_cli("profile")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl profile list")

      status, _, err = run_cli("profile", "show", "legal")
      expect(status).to eq(2)
      expect(err).to include('unknown profile command "show"')
    end
  end

  describe "init" do
    let(:conventions) { Kaleidl::Conventions.all.to_h { |c| [c.id, c] } }
    let(:flavors) { Kaleidl::Flavors.all.to_h { |f| [f.id, f] } }

    it "prints a convention's LML source by default" do
      status, output, = run_cli("init", "ietf-rfc")
      expect(status).to eq(0)
      expect(output).to eq(conventions["ietf-rfc"].lml)
      profile = Kaleidl.load_lml(output)
      expect(profile.instances).not_to be_empty
      expect(profile.style).not_to be_nil
    end

    it "prints the YAML realization with --format yaml" do
      status, output, = run_cli("init", "legal", "--format", "yaml")
      expect(status).to eq(0)
      expect(output).to eq(conventions["legal"].yaml)
      profile = Kaleidl.load_yaml(output)
      expect(profile.instances).not_to be_empty
      expect(profile.style).not_to be_nil
    end

    it "writes FILE with --out in both formats, leaving stdout empty" do
      Dir.mktmpdir do |dir|
        lml_path = File.join(dir, "book.lml")
        status, output, = run_cli("init", "book", "--out", lml_path)
        expect(status).to eq(0)
        expect(output).to be_empty
        expect(File.read(lml_path)).to eq(conventions["book"].lml)
        expect(Kaleidl.load_profile(lml_path).style).not_to be_nil

        yaml_path = File.join(dir, "book.yaml")
        status, output, = run_cli("init", "book", "--format", "yaml", "--out", yaml_path)
        expect(status).to eq(0)
        expect(output).to be_empty
        expect(File.read(yaml_path)).to eq(conventions["book"].yaml)
        expect(Kaleidl.load_profile(yaml_path).style).not_to be_nil
      end
    end

    it "prints a flavor's LML source by default with --flavor" do
      status, output, = run_cli("init", "--flavor", "iso")
      expect(status).to eq(0)
      expect(output).to eq(flavors["iso"].lml)
      profile = Kaleidl.load_lml(output)
      expect(profile.instances).not_to be_empty
      expect(profile.style).not_to be_nil
    end

    it "prints a flavor's YAML realization with --flavor --format yaml" do
      status, output, = run_cli("init", "--flavor", "gb", "--format", "yaml")
      expect(status).to eq(0)
      expect(output).to eq(flavors["gb"].yaml)
      profile = Kaleidl.load_yaml(output)
      expect(profile.instances).not_to be_empty
      expect(profile.style).not_to be_nil
    end

    it "writes a flavor's source to FILE with --flavor --out in both formats, leaving stdout empty" do
      Dir.mktmpdir do |dir|
        lml_path = File.join(dir, "iso.lml")
        status, output, = run_cli("init", "--flavor", "iso", "--out", lml_path)
        expect(status).to eq(0)
        expect(output).to be_empty
        expect(File.read(lml_path)).to eq(flavors["iso"].lml)
        expect(Kaleidl.load_profile(lml_path).style).not_to be_nil

        yaml_path = File.join(dir, "iso.yaml")
        status, output, = run_cli("init", "--flavor", "iso", "--format", "yaml", "--out", yaml_path)
        expect(status).to eq(0)
        expect(output).to be_empty
        expect(File.read(yaml_path)).to eq(flavors["iso"].yaml)
        expect(Kaleidl.load_profile(yaml_path).style).not_to be_nil
      end
    end

    it "accepts the hyphenated flavor ids (iala-guideline, oiml-cs)" do
      %w[iala-guideline oiml-cs].each do |id|
        status, lml, = run_cli("init", "--flavor", id)
        expect(status).to eq(0)
        expect(lml).to eq(flavors[id].lml)
        expect(Kaleidl.load_lml(lml).style).not_to be_nil

        status, yaml, = run_cli("init", "--flavor", id, "--format", "yaml")
        expect(status).to eq(0)
        expect(yaml).to eq(flavors[id].yaml)
        expect(Kaleidl.load_yaml(yaml).style).not_to be_nil
      end
    end

    it "exits 2 naming the valid ids for an unknown convention" do
      status, _, err = run_cli("init", "nonexistent")
      expect(status).to eq(2)
      expect(err).to include('unknown convention "nonexistent"')
      expect(err).to include("valid: ietf-rfc, ieee-sa, legal, patents, academic, book, markdown-docs")
    end

    it "exits 2 naming the valid ids for an unknown flavor" do
      status, _, err = run_cli("init", "--flavor", "nonexistent")
      expect(status).to eq(2)
      expect(err).to include('unknown flavor "nonexistent"')
      expect(err).to include("valid: #{Kaleidl::Flavors.ids.join(', ')}")
    end

    it "refuses a convention argument together with --flavor" do
      status, _, err = run_cli("init", "ietf-rfc", "--flavor", "bipm")
      expect(status).to eq(2)
      expect(err).to include("init takes either a convention argument or --flavor, not both")
    end

    it "is a usage error without a convention or a flavor" do
      status, _, err = run_cli("init")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl init CONVENTION")
    end

    it "is a usage error for a missing --flavor value" do
      status, _, err = run_cli("init", "--flavor")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl init CONVENTION")
    end

    it "is a usage error for an invalid format" do
      status, _, err = run_cli("init", "legal", "--format", "json")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl init CONVENTION")

      status, _, err = run_cli("init", "--flavor", "bipm", "--format", "json")
      expect(status).to eq(2)
      expect(err).to include("usage: kaleidl init CONVENTION")
    end
  end

  describe "version" do
    it "prints the gem version and the engine version" do
      status, output, = run_cli("version")
      expect(status).to eq(0)
      expect(output).to eq("kaleidl #{Kaleidl::VERSION} (engine #{Kaleidl.version})\n")
    end
  end

  describe "no or unknown command" do
    it "exits 2 on no command" do
      status, _, err = run_cli
      expect(status).to eq(2)
      expect(err).to include("no command given")
    end

    it "exits 2 on an unknown command" do
      status, _, err = run_cli("frobnicate")
      expect(status).to eq(2)
      expect(err).to include('unknown command "frobnicate"')
    end

    it "prints the usage on help" do
      status, output, = run_cli("help")
      expect(status).to eq(0)
      expect(output).to include("usage: kaleidl <command>")
    end

    it "names the label-report, profile list and init commands in the usage" do
      status, output, = run_cli("help")
      expect(status).to eq(0)
      expect(output).to include("label-report [--catalog FILE] [--compiled] [--format json|text] PROFILE DOCUMENT")
      expect(output).to include("profile list [--conventions|--flavors] [--json]")
      expect(output).to include("init CONVENTION [--format lml|yaml] [--out FILE]")
      expect(output).to include("init --flavor ID [--format lml|yaml] [--out FILE]")
    end
  end

  describe "the executable" do
    def run_exe(*argv)
      Open3.capture3(RbConfig.ruby, "-I#{lib}", exe, *argv)
    end

    it "labels the document to the expected map" do
      out, err, status = run_exe("label", profile_lml, document)
      expect(err).to be_empty
      expect(status.exitstatus).to eq(0)
      expect(JSON.parse(out)).to eq(expected)
    end

    it "prints the manifest of the document with the same two forms per label" do
      out, err, status = run_exe("label", profile_lml, document, "--format", "manifest")
      expect(err).to be_empty
      expect(status.exitstatus).to eq(0)
      manifest = JSON.parse(out)
      expect(manifest.transform_values { |entry| entry.slice("assignment", "reference") }).to eq(expected)
    end

    it "exits 1 on a missing document, saying why" do
      out, err, status = run_exe("label", profile_lml, "/nonexistent/document.json")
      expect(out).to be_empty
      expect(status.exitstatus).to eq(1)
      expect(err).to include("kaleidl: ")
    end

    it "prints the version" do
      out, err, status = run_exe("version")
      expect(err).to be_empty
      expect(status.exitstatus).to eq(0)
      expect(out).to eq("kaleidl #{Kaleidl::VERSION} (engine #{Kaleidl.version})\n")
    end

    it "lists the conventions and initializes a profile" do
      out, err, status = run_exe("profile", "list", "--json")
      expect(err).to be_empty
      expect(status.exitstatus).to eq(0)
      expect(JSON.parse(out).map { |entry| entry["id"] })
        .to eq(%w[ietf-rfc ieee-sa legal patents academic book markdown-docs])

      out, err, status = run_exe("init", "patents", "--format", "yaml")
      expect(err).to be_empty
      expect(status.exitstatus).to eq(0)
      expect(Kaleidl.load_yaml(out).style).not_to be_nil
    end

    it "lists the flavors and initializes a flavor profile" do
      out, err, status = run_exe("profile", "list", "--flavors", "--json")
      expect(err).to be_empty
      expect(status.exitstatus).to eq(0)
      expect(JSON.parse(out).map { |entry| entry["id"] }).to eq(Kaleidl::Flavors.ids)

      out, err, status = run_exe("init", "--flavor", "iso", "--format", "lml")
      expect(err).to be_empty
      expect(status.exitstatus).to eq(0)
      expect(Kaleidl.load_lml(out).style).not_to be_nil
    end

    it "prints a label report with the error-tolerant labeling" do
      out, err, status = run_exe("label-report", profile_lml, document)
      expect(err).to be_empty
      expect(status.exitstatus).to eq(0)
      report = JSON.parse(out)
      expect(report.keys).to eq(%w[labels anchors errors])
      expect(report["labels"]).to eq(expected)
      expect(report["errors"]).to eq([])
    end
  end
end
