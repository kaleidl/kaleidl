# frozen_string_literal: true

require "spec_helper"
require "json"

# Error-tolerant labeling (kaleidl/kaleidl-rs#136): Engine#label_report
# runs the same plan as #label but renders each element independently —
# a render or target-resolution failure is recorded as a LabelError and
# that element omitted from the result while every other element keeps
# its planned label. Planning failures return an empty result and the
# single error.
RSpec.describe "error-tolerant labeling (kaleidl/kaleidl-rs#136)" do
  let(:profile) { Kaleidl.load_lml(report_profile) }

  let(:report_profile) do
    <<~LML
      instance ReportStyle < LabelStyle {
        name = "Report"
        labellers = [PartLabeller, ClauseLabeller, CitationLabeller, FormsLabeller, SeqLabeller, CollisionLabeller, FailingCollisionLabeller, TargetAnchorLabeller]
        contexts = [CollectionContext, PartContext]
        templates = [PartLabelTemplate, ClauseLabelTemplate, CitationLabelTemplate, FormsLabelTemplate, SeqLabelTemplate, CollisionTemplate, PlainTemplate]
        sequences = [DecimalNumericSequence, TinySeq]
      }

      LabelContext "CollectionContext" { name = "collection" }

      LabelContext "PartContext" {
        name = "part"
        parent = ref:(CollectionContext)
      }

      LabelTemplate "PartLabelTemplate" { pattern = "Part %n" }

      Labeller "PartLabeller" {
        id = "part_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(CollectionContext)
        type = "part"
        anchor = "part-%n"
        template = ref:(PartLabelTemplate)
      }

      LabelTemplate "ClauseLabelTemplate" { pattern = "%pn.%n" }

      Labeller "ClauseLabeller" {
        id = "clause_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(PartContext)
        parent = ref:(PartLabeller)
        type = "clause"
        anchor = "clause-%h"
        template = ref:(ClauseLabelTemplate)
      }

      LabelTemplate "CitationLabelTemplate" { pattern = "see %target" }

      Labeller "CitationLabeller" {
        id = "citation_labeller"
        context = ref:(PartContext)
        type = "citation"
        template = ref:(CitationLabelTemplate)
      }

      LabelTemplate "FormsLabelTemplate" { pattern = "%target|%target_assignment|%target_h|%target_parent" }

      Labeller "FormsLabeller" {
        id = "forms_labeller"
        context = ref:(PartContext)
        type = "forms_citation"
        template = ref:(FormsLabelTemplate)
      }

      CharacterSequence "TinySeq" {
        characters = ["x"]
        expansion_rule = "none"
      }

      LabelTemplate "SeqLabelTemplate" { pattern = "%n" }

      Labeller "SeqLabeller" {
        id = "seq_labeller"
        sequence = ref:(TinySeq)
        context = ref:(PartContext)
        type = "seq_item"
        template = ref:(SeqLabelTemplate)
      }

      LabelTemplate "CollisionTemplate" { pattern = "%n" }

      Labeller "CollisionLabeller" {
        id = "collision_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(PartContext)
        type = "collision"
        anchor = "same"
        template = ref:(CollisionTemplate)
      }

      Labeller "FailingCollisionLabeller" {
        id = "failing_collision_labeller"
        context = ref:(PartContext)
        type = "failing_collision"
        anchor = "same"
        template = ref:(CitationLabelTemplate)
      }

      LabelTemplate "PlainTemplate" { pattern = "x" }

      Labeller "TargetAnchorLabeller" {
        id = "target_anchor_labeller"
        context = ref:(PartContext)
        type = "anchor_target"
        anchor = "%target"
        template = ref:(PlainTemplate)
      }
    LML
  end

  def el(type, id, target = nil)
    Kaleidl::ContentElement.new(type: type, id: id, target: target)
  end

  def part(id, children)
    Kaleidl::ContentElement.new(type: "part", id: id,
                                label_context: "PartContext", children: children)
  end

  def collection(children)
    Kaleidl::ContentElement.new(type: "collection", id: "coll",
                                label_context: "CollectionContext", children: children)
  end

  def signature(result)
    result.labels_by_element_id.transform_values do |label|
      [label.value, label.global_value, label.hierarchical,
       label.sequence_value, label.position, label.labeller_id,
       label.content_element, label.anchor]
    end
  end

  it "equals label() when there are no errors" do
    tree = collection([
                        part("p1", [
                               el("clause", "c1"),
                               el("clause", "c2"),
                               el("citation", "r1", "c2"),
                             ]),
                      ])
    strict = Kaleidl::Runtime::Engine.new(profile).label(tree)
    report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)

    expect(report.errors).to eq([])
    expect(report.result).to be_a(Kaleidl::Runtime::Result)
    expect(signature(report.result)).to eq(signature(strict))
    expect(report.result.anchors_by_element_id)
      .to eq(strict.anchors_by_element_id)
    expect(report.result.anchors_by_element_id["c1"]).to eq("clause-1.1")
  end

  describe "planning failure" do
    let(:tree) do
      collection([
                   part("p1", [
                          el("clause", "c1"),
                          el("seq_item", "s1"),
                          el("seq_item", "s2"),
                        ]),
                 ])
    end

    it "returns an empty result and the single planning error" do
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)

      expect(report.result).to be_empty
      expect(report.errors.size).to eq(1)
      error = report.errors.first
      expect(error.element).to be_nil
      expect(error.code).to eq("KALEIDL_SEQUENCE_EXHAUSTED")
      expect(error.message)
        .to eq("sequence exhausted at position 2 (expansion_rule none)")
    end

    it "leaves the strict label() raising" do
      engine = Kaleidl::Runtime::Engine.new(profile)
      expect { engine.label(tree) }
        .to raise_error(Kaleidl::SequenceExhaustedError)
    end
  end

  describe "render-phase failures" do
    it "omits the element whose template uses a target placeholder with no target" do
      tree = collection([
                          part("p1", [
                                 el("clause", "c1"),
                                 el("citation", "bad"),
                               ]),
                        ])
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)

      expect(report.result.labels_by_element_id.keys).to eq(%w[p1 c1])
      expect(report.errors.map(&:element)).to eq(["bad"])
      error = report.errors.first
      expect(error.code).to eq("KALEIDL_RESOLUTION_ERROR")
      expect(error.message)
        .to eq('template "see %target" uses %target but the element has no target')
    end

    it "omits a target that names no labeled element and the elements targeting it" do
      tree = collection([
                          part("p1", [
                                 el("clause", "c1"),
                                 el("citation", "bad", "absent"),
                                 el("citation", "dep", "bad"),
                                 el("citation", "good", "c1"),
                               ]),
                        ])
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)

      expect(report.result.labels_by_element_id.keys)
        .to eq(%w[p1 c1 good])
      expect(report.errors.map(&:element)).to eq(%w[bad dep])
      report.errors.each do |error|
        expect(error.code).to eq("KALEIDL_RESOLUTION_ERROR")
        expect(error.message)
          .to eq('target reference names no labeled element: "absent"')
      end
    end

    it "omits both elements of a target cycle and labels the rest" do
      tree = collection([
                          part("p1", [
                                 el("clause", "c1"),
                                 el("citation", "a", "b"),
                                 el("citation", "b", "a"),
                                 el("citation", "ok", "c1"),
                               ]),
                        ])
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)

      expect(report.result.labels_by_element_id.keys).to eq(%w[p1 c1 ok])
      expect(report.errors.map(&:element)).to eq(%w[a b])
      expect(report.errors.map(&:code)).to eq(%w[
                                                KALEIDL_RESOLUTION_ERROR KALEIDL_RESOLUTION_ERROR
                                              ])
      expect(report.errors.map(&:message)).to all(
        match(/cyclic target reference through element/),
      )
    end

    it "omits an element whose %target_h names a target without a hierarchical label" do
      tree = collection([
                          part("p1", [
                                 el("citation", "seqless", "c1"),
                                 el("clause", "c1"),
                                 el("forms_citation", "f", "seqless"),
                               ]),
                        ])
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)

      expect(report.result.labels_by_element_id.keys).to eq(%w[p1 seqless c1])
      expect(report.errors.map(&:element)).to eq(["f"])
      expect(report.errors.first.message)
        .to eq('template uses %target_h but the target element "seqless" ' \
               "has no hierarchical label")
    end

    it "fails an element whose anchor cannot render" do
      tree = collection([
                          part("p1", [
                                 el("clause", "c1"),
                                 el("anchor_target", "a"),
                               ]),
                        ])
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)

      expect(report.result.labels_by_element_id.keys).to eq(%w[p1 c1])
      expect(report.errors.map(&:element)).to eq(["a"])
      expect(report.errors.first.message)
        .to eq('template "%target" uses %target but the element has no target')
    end

    it "fails an element whose anchor targets an unknown id" do
      tree = collection([
                          part("p1", [
                                 el("clause", "c1"),
                                 el("anchor_target", "a", "absent"),
                               ]),
                        ])
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)

      expect(report.result.labels_by_element_id.keys).to eq(%w[p1 c1])
      expect(report.errors.map(&:element)).to eq(["a"])
      expect(report.errors.first.code).to eq("KALEIDL_RESOLUTION_ERROR")
      expect(report.errors.first.message)
        .to eq('target reference names no labeled element: "absent"')
    end

    it "records errors in document/plan order" do
      tree = collection([
                          part("p1", [
                                 el("citation", "r0"),
                                 el("clause", "c1"),
                                 el("citation", "bad", "absent"),
                                 el("citation", "dep", "bad"),
                                 el("citation", "good", "c1"),
                               ]),
                        ])
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)

      expect(report.errors.map(&:element)).to eq(%w[r0 bad dep])
    end

    it "assigns unique anchors among the surviving elements only" do
      tree = collection([
                          part("p1", [
                                 el("collision", "c1"),
                                 el("failing_collision", "bad", "absent"),
                                 el("collision", "c2"),
                               ]),
                        ])
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)

      expect(report.result.labels_by_element_id.keys).to eq(%w[p1 c1 c2])
      expect(report.result.anchors_by_element_id)
        .to eq("p1" => "part-1", "c1" => "same", "c2" => "same-2")
      expect(report.errors.map(&:element)).to eq(["bad"])
    end

    it "leaves the strict label() raising on the same tree" do
      tree = collection([
                          part("p1", [el("citation", "bad", "absent")]),
                        ])
      engine = Kaleidl::Runtime::Engine.new(profile)
      expect { engine.label(tree) }
        .to raise_error(Kaleidl::ResolutionError,
                        'target reference names no labeled element: "absent"')
    end
  end

  describe "LabelError" do
    it "carries element, code and message in its hash and JSON forms" do
      tree = collection([
                          part("p1", [el("citation", "bad", "absent")]),
                        ])
      error = Kaleidl::Runtime::Engine.new(profile).label_report(tree).errors.first

      expect(error).to be_a(Kaleidl::Runtime::LabelError)
      expect(error.element).to eq("bad")
      expect(error.code).to eq("KALEIDL_RESOLUTION_ERROR")
      expect(error.to_hash).to eq(
        "element" => "bad",
        "code" => "KALEIDL_RESOLUTION_ERROR",
        "message" => 'target reference names no labeled element: "absent"',
      )
      expect(JSON.parse(error.to_json)).to eq(error.to_hash)
      expect(Kaleidl::Runtime::LabelError.from_json(error.to_json).to_hash)
        .to eq(error.to_hash)
    end

    it "emits element null when the element has no id" do
      tree = collection([
                          part("p1", [el("citation", nil)]),
                        ])
      error = Kaleidl::Runtime::Engine.new(profile).label_report(tree).errors.first

      expect(error.element).to be_nil
      expect(error.to_hash["element"]).to be_nil
      expect(JSON.parse(error.to_json)).to include("element" => nil)
    end

    it "turns into a Precono::Diagnostic with the kaleidl.element metadata" do
      tree = collection([
                          part("p1", [el("citation", "bad", "absent")]),
                        ])
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)
      error = report.errors.first
      diagnostic = error.diagnostic

      expect(diagnostic).to be_a(Precono::Diagnostic)
      expect(diagnostic.code).to eq("KALEIDL_RESOLUTION_ERROR")
      expect(diagnostic.severity).to eq("error")
      expect(diagnostic.message).to eq(error.message)
      expect(diagnostic.source).to eq("kaleidl")
      expect(diagnostic.classification).to eq("internal")
      expect(diagnostic.metadata).to eq("kaleidl.element" => "bad")
      expect(diagnostic.to_h)
        .to eq(Kaleidl.diagnostic_for_label_error(error).to_h)
      expect(report.diagnostics.map(&:to_h))
        .to eq([diagnostic.to_h])
      expect(Precono.validate("diagnostic", diagnostic.to_h)).to eq([])
      expect(
        Precono.validate_with_registry(
          "diagnostic", diagnostic.to_h, [Kaleidl.precono_profile]
        ),
      ).to eq([])
    end

    it "omits the kaleidl.element metadata when the error has no element" do
      tree = collection([
                          part("p1", [el("citation", nil)]),
                        ])
      error = Kaleidl::Runtime::Engine.new(profile).label_report(tree).errors.first
      diagnostic = error.diagnostic

      expect(diagnostic.metadata).to be_nil
      expect(diagnostic.code).to eq("KALEIDL_RESOLUTION_ERROR")
      expect(Precono.validate("diagnostic", diagnostic.to_h)).to eq([])
    end

    it "projects a report's errors to SARIF through Precono.to_sarif" do
      tree = collection([
                          part("p1", [
                                 el("seq_item", "s1"),
                                 el("seq_item", "s2"),
                               ]),
                        ])
      report = Kaleidl::Runtime::Engine.new(profile).label_report(tree)
      sarif = Precono.to_sarif(report.diagnostics)
      result = sarif["runs"].first["results"].first

      expect(result["ruleId"]).to eq("KALEIDL_SEQUENCE_EXHAUSTED")
      expect(result["level"]).to eq("error")
      expect(Precono.validate_profile(Kaleidl.precono_profile)).to eq([])
    end
  end

  it "resets engine state between runs" do
    engine = Kaleidl::Runtime::Engine.new(profile)
    bad = collection([part("p1", [el("citation", "bad", "absent")])])
    good = collection([part("p1", [el("clause", "c1")])])

    first = engine.label_report(bad)
    expect(first.errors.map(&:element)).to eq(["bad"])
    second = engine.label_report(good)
    expect(second.errors).to eq([])
    expect(second.result.labels_by_element_id.keys).to eq(%w[p1 c1])
    expect(second.result.anchors_by_element_id)
      .to eq("p1" => "part-1", "c1" => "clause-1.1")
  end
end
