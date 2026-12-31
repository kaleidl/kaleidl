# frozen_string_literal: true

require "spec_helper"
require "json"

# Document lint (kaleidl/kaleidl-rs#136): structural findings over a
# content tree alone, no profile needed — every element in depth-first
# pre-order, per element in the fixed rule order missing_element_id,
# duplicate_element_id, self_target, dangling_target.
RSpec.describe "document lint (kaleidl/kaleidl-rs#136)" do
  def el(type, id, target = nil, children = [])
    Kaleidl::ContentElement.new(type: type, id: id, target: target,
                                children: children)
  end

  def finding_hashes(tree)
    Kaleidl.lint_document(tree).map(&:to_hash)
  end

  it "reports a clean tree as no findings" do
    tree = el("document", "doc", nil, [
                el("clause", "c1", nil, [el("figure", "f1")]),
                el("clause", "c2", "c1"),
                el("citation", "ref", "c2"),
              ])
    expect(Kaleidl.lint_document(tree)).to eq([])
  end

  it "reports a missing id (nil or empty) as a warning with no element" do
    tree = el("document", "doc", nil, [
                el("clause", nil),
                el("figure", ""),
              ])
    expect(finding_hashes(tree)).to eq([
                                         {
                                           "code" => "missing_element_id",
                                           "severity" => "warning",
                                           "element" => nil,
                                           "message" => "Element of type 'clause' has no id.",
                                         },
                                         {
                                           "code" => "missing_element_id",
                                           "severity" => "warning",
                                           "element" => nil,
                                           "message" => "Element of type 'figure' has no id.",
                                         },
                                       ])
  end

  it "reports each repeated id after the first occurrence as an error" do
    tree = el("document", "doc", nil, [
                el("clause", "dup"),
                el("clause", "dup"),
                el("clause", "dup"),
              ])
    expect(finding_hashes(tree)).to eq([
                                         {
                                           "code" => "duplicate_element_id",
                                           "severity" => "error",
                                           "element" => "dup",
                                           "message" => "Element id 'dup' is used by more than one element.",
                                         },
                                         {
                                           "code" => "duplicate_element_id",
                                           "severity" => "error",
                                           "element" => "dup",
                                           "message" => "Element id 'dup' is used by more than one element.",
                                         },
                                       ])
  end

  it "reports an element targeting its own id as an error" do
    tree = el("document", "doc", "doc")
    expect(finding_hashes(tree)).to eq([
                                         {
                                           "code" => "self_target",
                                           "severity" => "error",
                                           "element" => "doc",
                                           "message" => "Element 'doc' targets itself.",
                                         },
                                       ])
  end

  it "reports a target naming no element id anywhere in the tree" do
    tree = el("document", "doc", "missing", [
                el("clause", "c1", "ghost"),
                el("clause", nil, "nope"),
              ])
    expect(finding_hashes(tree)).to eq([
                                         {
                                           "code" => "dangling_target",
                                           "severity" => "error",
                                           "element" => "doc",
                                           "message" => "Element 'doc' targets unknown element id 'missing'.",
                                         },
                                         {
                                           "code" => "dangling_target",
                                           "severity" => "error",
                                           "element" => "c1",
                                           "message" => "Element 'c1' targets unknown element id 'ghost'.",
                                         },
                                         {
                                           "code" => "missing_element_id",
                                           "severity" => "warning",
                                           "element" => nil,
                                           "message" => "Element of type 'clause' has no id.",
                                         },
                                         {
                                           "code" => "dangling_target",
                                           "severity" => "error",
                                           "element" => nil,
                                           "message" => "Element without id targets unknown element id 'nope'.",
                                         },
                                       ])
  end

  it "resolves targets against elements later in the tree" do
    tree = el("document", "doc", nil, [
                el("citation", "ref", "later"),
                el("clause", "later", nil, [el("figure", "deep")]),
              ])
    expect(Kaleidl.lint_document(tree)).to eq([])
  end

  it "walks depth-first pre-order and emits per-element findings in rule order" do
    tree = el("document", "doc", nil, [
                el("clause", nil),
                el("clause", "dup", "ghost", [
                     el("clause", "dup", "dup"),
                   ]),
                el("clause", "dup", "ghost"),
                el("figure", nil, "nope"),
                el("clause", "selfy", "selfy"),
              ])
    expect(Kaleidl.lint_document(tree).map { |f| [f.code, f.severity, f.element] })
      .to eq([
               ["missing_element_id", "warning", nil],
               %w[dangling_target error dup],
               %w[duplicate_element_id error dup],
               %w[self_target error dup],
               %w[duplicate_element_id error dup],
               %w[dangling_target error dup],
               ["missing_element_id", "warning", nil],
               ["dangling_target", "error", nil],
               %w[self_target error selfy],
             ])
  end

  describe "DocumentFinding" do
    let(:tree) { el("document", nil, "ghost") }
    let(:finding) { Kaleidl.lint_document(tree).first }

    it "exposes the finding fields" do
      expect(finding).to be_a(Kaleidl::DocumentFinding)
      expect(finding.code).to eq("missing_element_id")
      expect(finding.severity).to eq("warning")
      expect(finding.element).to be_nil
      expect(finding.message).to eq("Element of type 'document' has no id.")
    end

    it "has a hash form with a null element" do
      expect(finding.to_hash).to eq(
        "code" => "missing_element_id",
        "severity" => "warning",
        "element" => nil,
        "message" => "Element of type 'document' has no id.",
      )
    end

    it "has a JSON form emitting element null when absent" do
      json = JSON.parse(finding.to_json)
      expect(json).to eq(
        "code" => "missing_element_id",
        "severity" => "warning",
        "element" => nil,
        "message" => "Element of type 'document' has no id.",
      )
      expect(Kaleidl::DocumentFinding.from_json(finding.to_json).to_hash)
        .to eq(finding.to_hash)
    end

    it "emits the element id in the JSON form when present" do
      tree = el("document", "doc", "doc")
      json = JSON.parse(Kaleidl.lint_document(tree).first.to_json)
      expect(json).to eq(
        "code" => "self_target",
        "severity" => "error",
        "element" => "doc",
        "message" => "Element 'doc' targets itself.",
      )
    end
  end

  describe "Precono diagnostics" do
    let(:tree) do
      el("document", "doc", nil, [
           el("clause", nil),
           el("clause", "dup", "ghost"),
           el("clause", "dup", "dup"),
         ])
    end

    it "declares the four document-lint codes and the kaleidl.element extension" do
      fragment = Kaleidl.precono_profile
      expect(Precono.validate_profile(fragment)).to eq([])
      expect(fragment["codes"].keys).to include(
        "KALEIDL_MISSING_ELEMENT_ID",
        "KALEIDL_DUPLICATE_ELEMENT_ID",
        "KALEIDL_SELF_TARGET",
        "KALEIDL_DANGLING_TARGET",
      )
      expect(fragment["codes"]["KALEIDL_MISSING_ELEMENT_ID"]["default_severity"])
        .to eq("warning")
      expect(fragment["codes"]["KALEIDL_DUPLICATE_ELEMENT_ID"]["default_severity"])
        .to eq("error")
      expect(fragment["codes"]["KALEIDL_SELF_TARGET"]["default_severity"])
        .to eq("error")
      expect(fragment["codes"]["KALEIDL_DANGLING_TARGET"]["default_severity"])
        .to eq("error")
      element_extension = fragment["extensions"]["kaleidl.element"]
      expect(element_extension["type"]).to eq("string")
      expect(element_extension["applies_to"]).to eq(["Diagnostic"])
      expect(element_extension["classification"]).to eq("public")
    end

    it "maps findings to Precono::Diagnostic values" do
      findings = Kaleidl.lint_document(tree)
      diagnostics = Kaleidl.document_lint_diagnostics(findings)

      expect(diagnostics.size).to eq(findings.size)
      expect(diagnostics.map(&:code)).to eq(%w[
                                              KALEIDL_MISSING_ELEMENT_ID
                                              KALEIDL_DANGLING_TARGET
                                              KALEIDL_DUPLICATE_ELEMENT_ID
                                              KALEIDL_SELF_TARGET
                                            ])
      expect(diagnostics.map(&:severity)).to eq(%w[warning error error error])
      expect(diagnostics.map(&:message)).to eq(findings.map(&:message))
      expect(diagnostics.map(&:metadata)).to eq([
                                                  nil,
                                                  { "kaleidl.element" => "dup" },
                                                  { "kaleidl.element" => "dup" },
                                                  { "kaleidl.element" => "dup" },
                                                ])
      diagnostics.each do |diagnostic|
        expect(diagnostic).to be_a(Precono::Diagnostic)
        expect(diagnostic.source).to eq("kaleidl")
        expect(diagnostic.classification).to eq("internal")
        expect(Precono.validate("diagnostic", diagnostic.to_h)).to eq([])
        expect(
          Precono.validate_with_registry(
            "diagnostic", diagnostic.to_h, [Kaleidl.precono_profile]
          ),
        ).to eq([])
      end
    end

    it "is the finding's diagnostic method" do
      finding = Kaleidl.lint_document(el("document", "doc", "doc")).first
      expect(finding.diagnostic.to_h)
        .to eq(Kaleidl.diagnostic_for_document_finding(finding).to_h)
    end

    it "projects the document-lint diagnostics to SARIF" do
      diagnostics = Kaleidl.document_lint_diagnostics(Kaleidl.lint_document(tree))
      sarif = Precono.to_sarif(diagnostics)
      run = sarif["runs"].first

      expect(sarif["version"]).to eq("2.1.0")
      expect(run["results"].map { |result| result["ruleId"] }).to eq(%w[
                                                                       KALEIDL_MISSING_ELEMENT_ID
                                                                       KALEIDL_DANGLING_TARGET
                                                                       KALEIDL_DUPLICATE_ELEMENT_ID
                                                                       KALEIDL_SELF_TARGET
                                                                     ])
      expect(run["results"].map { |result| result["level"] })
        .to eq(%w[warning error error error])
      expect(run["tool"]["driver"]["rules"].map { |rule| rule["id"] })
        .to include("KALEIDL_DANGLING_TARGET")
    end
  end
end
