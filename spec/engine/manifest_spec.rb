# frozen_string_literal: true

require "spec_helper"
require "json"

# The label manifest (kaleidl/kaleidl-rs#85, anchor since #136): every
# labeled element's full label record — assignment, reference,
# hierarchical, sequence_value, position, labeller_id and anchor (null
# when absent) — keyed by element id in document order.
RSpec.describe "the label manifest (kaleidl/kaleidl-rs#85)" do
  let(:profile) { Kaleidl.load_profile(LADL_MN112A_PROFILE) }

  def el(type, id, children = [], context: nil, target: nil)
    Kaleidl::ContentElement.new(id: id, type: type, label_context: context,
                                children: children, target: target)
  end

  let(:tree) do
    el("document", "doc", [
         el("clause", "c1", [
              el("subclause", "s1"),
              el("figure", "f1"),
              el("note", "n1"),
            ], context: "ClauseContext"),
         el("clause", "c2", [
              el("figure", "f2"),
              el("note", "n2"),
              el("note", "n3"),
            ], context: "ClauseContext"),
         el("annex", "ax1", [
              el("clause", "ax1c1", [], context: "AnnexClauseContext"),
            ], context: "AnnexContext"),
       ], context: "DocumentContext")
  end

  let(:result) { Kaleidl::Runtime::Engine.new(profile).label(tree) }

  let(:expected_manifest) do
    {
      "c1" => { "assignment" => "Clause 1", "reference" => "Clause 1",
                "hierarchical" => "1", "sequence_value" => "1",
                "position" => 1, "labeller_id" => "clause_labeller",
                "anchor" => nil },
      "s1" => { "assignment" => "1.1", "reference" => "1.1",
                "hierarchical" => "1.1", "sequence_value" => "1",
                "position" => 1, "labeller_id" => "subclause_labeller",
                "anchor" => nil },
      "f1" => { "assignment" => "Figure 1", "reference" => "Figure 1",
                "hierarchical" => "1", "sequence_value" => "1",
                "position" => 1, "labeller_id" => "figure_labeller",
                "anchor" => nil },
      "n1" => { "assignment" => "NOTE", "reference" => "Clause 1, NOTE",
                "hierarchical" => "1", "sequence_value" => "1",
                "position" => 1, "labeller_id" => "note_labeller",
                "anchor" => nil },
      "c2" => { "assignment" => "Clause 2", "reference" => "Clause 2",
                "hierarchical" => "2", "sequence_value" => "2",
                "position" => 2, "labeller_id" => "clause_labeller",
                "anchor" => nil },
      "f2" => { "assignment" => "Figure 2", "reference" => "Figure 2",
                "hierarchical" => "2", "sequence_value" => "2",
                "position" => 2, "labeller_id" => "figure_labeller",
                "anchor" => nil },
      "n2" => { "assignment" => "NOTE 1", "reference" => "Clause 2, NOTE 1",
                "hierarchical" => "1", "sequence_value" => "1",
                "position" => 1, "labeller_id" => "note_labeller",
                "anchor" => nil },
      "n3" => { "assignment" => "NOTE 2", "reference" => "Clause 2, NOTE 2",
                "hierarchical" => "2", "sequence_value" => "2",
                "position" => 2, "labeller_id" => "note_labeller",
                "anchor" => nil },
      "ax1" => { "assignment" => "Annex A", "reference" => "Annex A",
                 "hierarchical" => "A", "sequence_value" => "A",
                 "position" => 1, "labeller_id" => "annex_labeller",
                 "anchor" => nil },
      "ax1c1" => { "assignment" => "A.1", "reference" => "A.1",
                   "hierarchical" => "A.1", "sequence_value" => "1",
                   "position" => 1, "labeller_id" => "annex_clause_labeller",
                   "anchor" => nil },
    }
  end

  describe "Result#manifest" do
    it "returns every labeled element's full record in document order" do
      expect(result.manifest).to eq(expected_manifest)
      expect(result.manifest.keys).to eq(
        %w[c1 s1 f1 n1 c2 f2 n2 n3 ax1 ax1c1]
      )
    end

    it "carries the seven record keys in the core's order, anchor included as null" do
      result.manifest.each do |id, entry|
        expect(entry.keys).to eq(
          %w[assignment reference hierarchical sequence_value position
             labeller_id anchor]
        ), id
        expect(entry).to have_key("anchor")
      end
    end

    it "omits elements without an id and keeps a repeated id's first position with its last label" do
      tree = el("document", "doc", [
                  el("clause", "dup"),
                  el("clause", nil),
                  el("clause", "other"),
                  el("clause", ""),
                  el("clause", "dup"),
                ], context: "DocumentContext")
      manifest = Kaleidl::Runtime::Engine.new(profile).label(tree).manifest
      expect(manifest.keys).to eq(%w[dup other])
      # The id-less elements still take their counter positions: the last
      # dup is the fifth clause.
      expect(manifest["dup"]).to include(
        "assignment" => "Clause 5", "reference" => "Clause 5",
        "hierarchical" => "5", "sequence_value" => "5", "position" => 5
      )
      expect(manifest["other"]).to include("assignment" => "Clause 3")
    end

    it "is empty for an unlabeled tree" do
      manifest = Kaleidl::Runtime::Engine.new(profile).label(el("document", "doc")).manifest
      expect(manifest).to eq({})
    end
  end

  describe "Label#manifest" do
    it "is the label's own record, matching its Result entry" do
      label = result.labels_by_element_id["n3"]
      expect(label.manifest).to eq(expected_manifest["n3"])
      expect(label.manifest).to eq(result.manifest["n3"])
    end

    it "includes anchor as null when the labeller declares none" do
      label = Kaleidl::Label.new(value: "Clause 1", global_value: "Clause 1",
                                 content_element: "c1")
      expect(label.manifest).to include("assignment" => "Clause 1",
                                        "reference" => "Clause 1", "anchor" => nil)
    end
  end

  describe "anchors in the manifest" do
    let(:anchor_profile) do
      Kaleidl.load_yaml(<<~YAML)
        schema: mn112/1
        instances:
        - name: Style
          type: LabelStyle
          properties:
            name: "Anchors"
            labellers: [ref: ClauseLabeller, ref: NoteLabeller]
            contexts: [ref: DocContext]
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
            anchor: "clause-%h"
        - name: NoteLabeller
          type: Labeller
          properties:
            id: note_labeller
            context: {ref: DocContext}
            type: note
            template: [ref: NoteTemplate]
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

    it "carries each assigned anchor and null where the labeller declares none" do
      tree = el("document", "doc", [
                  el("clause", "c1"), el("clause", "c2"), el("note", "n1"),
                ], context: "DocContext")
      manifest = Kaleidl::Runtime::Engine.new(anchor_profile).label(tree).manifest
      expect(manifest["c1"]["anchor"]).to eq("clause-1")
      expect(manifest["c2"]["anchor"]).to eq("clause-2")
      expect(manifest["n1"]["anchor"]).to be_nil
    end

    it "labels the anchor's own record with the rendered anchor" do
      tree = el("document", "doc", [el("clause", "c1")], context: "DocContext")
      label = Kaleidl::Runtime::Engine.new(anchor_profile).label(tree).labels_by_element_id["c1"]
      expect(label.manifest).to eq(
        "assignment" => "1", "reference" => "Clause 1",
        "hierarchical" => "1", "sequence_value" => "1",
        "position" => 1, "labeller_id" => "clause_labeller",
        "anchor" => "clause-1"
      )
    end
  end

  describe "Engine manifest output" do
    it "exposes the last run's manifest and its JSON form" do
      engine = Kaleidl::Runtime::Engine.new(profile)
      labeled = engine.label(tree)
      expect(engine.manifest).to eq(labeled.manifest)
      expect(engine.manifest).to eq(expected_manifest)
      expect(engine.manifest_json).to eq(labeled.manifest_json)
    end

    it "renders manifest_json as pretty-printed JSON with a trailing newline" do
      json = result.manifest_json
      expect(json).to end_with("\n")
      expect(json).to include("\n  \"c1\": {\n")
      expect(JSON.parse(json)).to eq(expected_manifest)
    end

    it "renders an empty manifest as {} with a trailing newline on every Ruby version" do
      expect(Kaleidl::Runtime::Result.new.manifest_json).to eq("{}\n")

      engine = Kaleidl::Runtime::Engine.new(profile)
      engine.label(el("document", "doc", [], context: "DocumentContext"))
      expect(engine.manifest).to eq({})
      expect(engine.manifest_json).to eq("{}\n")
    end
  end
end
