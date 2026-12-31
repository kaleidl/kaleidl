# frozen_string_literal: true

require "spec_helper"
require "json"

# Anchors (kaleidl/kaleidl-rs#136): a Labeller's optional `anchor`
# property is an inline template pattern rendered after the local label
# and made unique per document by `base-2`, `base-3`, ... suffixing.
RSpec.describe "anchors (kaleidl/kaleidl-rs#136)" do
  def el(type, id, children = [], context: nil, target: nil)
    Kaleidl::ContentElement.new(id: id, type: type, label_context: context,
                                children: children, target: target)
  end

  def colliding_profile(first, second)
    <<~LML
      instance CollisionStyle < LabelStyle {
        name = "Collisions"
        labellers = [ClauseLabeller, NoteLabeller]
        contexts = [DocumentContext]
        templates = [ClauseLabelTemplate, NoteLabelTemplate]
        sequences = [DecimalNumericSequence]
      }
      LabelContext "DocumentContext" { name = "document" }
      LabelTemplate "ClauseLabelTemplate" { pattern = "Clause %n" }
      LabelTemplate "NoteLabelTemplate" { pattern = "NOTE %n" }
      Labeller "ClauseLabeller" {
        id = "clause_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(DocumentContext)
        type = "clause"
        anchor = "#{first}"
        template = ref:(ClauseLabelTemplate)
      }
      Labeller "NoteLabeller" {
        id = "note_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(DocumentContext)
        type = "note"
        anchor = "#{second}"
        template = ref:(NoteLabelTemplate)
      }
    LML
  end

  let(:anchor_profile) do
    <<~LML
      instance AnchorStyle < LabelStyle {
        name = "Anchors"
        labellers = [ClauseLabeller, SubclauseLabeller, NoteLabeller, CitationLabeller]
        contexts = [DocumentContext, ClauseContext]
        templates = [ClauseLabelTemplate, ClauseGlobalLabelTemplate, SubclauseLabelTemplate, NoteLabelTemplate, CitationLabelTemplate]
        sequences = [DecimalNumericSequence]
      }

      LabelContext "DocumentContext" { name = "document" }

      LabelContext "ClauseContext" {
        name = "clause"
        parent = ref:(DocumentContext)
      }

      LabelTemplate "ClauseLabelTemplate" { pattern = "Clause %n" }

      LabelTemplate "ClauseGlobalLabelTemplate" { pattern = "Clause %n" }

      LabelTemplate "SubclauseLabelTemplate" { pattern = "%pn.%n" }

      LabelTemplate "NoteLabelTemplate" { pattern = "NOTE %n" }

      LabelTemplate "CitationLabelTemplate" { pattern = "see %target" }

      Labeller "ClauseLabeller" {
        id = "clause_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(DocumentContext)
        type = "clause"
        anchor = "clause-%h"
        template = ref:(ClauseLabelTemplate)
        global_template = ref:(ClauseGlobalLabelTemplate)
      }

      Labeller "SubclauseLabeller" {
        id = "subclause_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(ClauseContext)
        parent = ref:(ClauseLabeller)
        type = "subclause"
        anchor = "%parent|%pn|%h|%n|%self|{clause}"
        template = ref:(SubclauseLabelTemplate)
      }

      Labeller "NoteLabeller" {
        id = "note_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(ClauseContext)
        parent = ref:(ClauseLabeller)
        type = "note"
        anchor = "note-%n"
        template = ref:(NoteLabelTemplate)
      }

      Labeller "CitationLabeller" {
        id = "citation_labeller"
        context = ref:(DocumentContext)
        type = "citation"
        anchor = "anchor-%target_assignment"
        template = ref:(CitationLabelTemplate)
      }
    LML
  end

  let(:profile) { Kaleidl.load_lml(anchor_profile) }

  describe "the anchor property on Labeller" do
    it "is declared through the model and carried by the hash mapping" do
      labeller = profile.labeller("ClauseLabeller")
      expect(labeller.anchor).to eq("clause-%h")
      expect(labeller.to_hash["anchor"]).to eq("clause-%h")
      expect(Kaleidl::Labeller.from_hash(labeller.to_hash).anchor).to eq("clause-%h")
    end

    it "is nil for labellers that declare no anchor" do
      fixture = Kaleidl.load_profile(LADL_MN112A_PROFILE)
      expect(fixture.labeller("ClauseLabeller").anchor).to be_nil
      expect(fixture.labeller("ClauseLabeller").to_hash).not_to have_key("anchor")
    end

    it "loads from the YAML realization" do
      yaml = <<~YAML
        schema: mn112/1
        instances:
        - name: Style
          type: LabelStyle
          properties:
            name: "Anchors"
            labellers: [ref: ClauseLabeller]
            contexts: [ref: DocumentContext]
            templates: [ref: ClauseLabelTemplate]
        - name: DocumentContext
          type: LabelContext
          properties: { name: document }
        - name: ClauseLabelTemplate
          type: LabelTemplate
          properties: { pattern: "Clause %n" }
        - name: ClauseLabeller
          type: Labeller
          properties:
            id: clause_labeller
            sequence: {ref: DecimalNumericSequence}
            context: {ref: DocumentContext}
            type: clause
            anchor: "clause-%h"
            template: [ref: ClauseLabelTemplate]
      YAML
      loaded = Kaleidl.load_yaml(yaml)
      expect(loaded.labeller("ClauseLabeller").anchor).to eq("clause-%h")
      expect(loaded.labeller("ClauseLabeller").to_hash["anchor"]).to eq("clause-%h")
    end

    it "survives the to_lml round trip" do
      reparsed = Kaleidl::ProfileLoader.load_lml(profile.to_lml)
      expect(reparsed.labeller("ClauseLabeller").anchor).to eq("clause-%h")
      expect(reparsed.labeller("SubclauseLabeller").anchor)
        .to eq("%parent|%pn|%h|%n|%self|{clause}")
      expect(reparsed.labeller("CitationLabeller").anchor)
        .to eq("anchor-%target_assignment")
    end
  end

  describe "anchor rendering" do
    it "renders the anchor after the local label with the local template's bindings" do
      tree = el("document", "doc", [
                  el("clause", "c1", [
                       el("subclause", "c1s1"),
                     ], context: "ClauseContext"),
                ], context: "DocumentContext")
      result = Kaleidl::Runtime::Engine.new(profile).label(tree)
      labels = result.labels_by_element_id

      expect(labels["c1"].value).to eq("Clause 1")
      expect(labels["c1"].anchor).to eq("clause-1")
      expect(labels["c1s1"].value).to eq("1.1")
      # %parent = carrier global "Clause 1", %pn = "1", %h = "1.1",
      # %n = "1", %self = rendered local "1.1", {clause} = "Clause".
      expect(labels["c1s1"].anchor).to eq("Clause 1|1|1.1|1|1.1|Clause")
    end

    it "resolves term tokens through the labels dictionary" do
      tree = el("document", "doc", [
                  el("clause", "c1", [el("subclause", "c1s1")], context: "ClauseContext"),
                ], context: "DocumentContext")
      engine = Kaleidl::Runtime::Engine.new(profile, labels: { "clause" => "Article" })
      labels = engine.label(tree).labels_by_element_id
      expect(labels["c1s1"].anchor).to eq("Clause 1|1|1.1|1|1.1|Article")
    end

    it "resolves %target placeholders in an anchor against the element's target" do
      tree = el("document", "doc", [
                  el("clause", "c1"),
                  el("citation", "r1", target: "c1"),
                ], context: "DocumentContext")
      labels = Kaleidl::Runtime::Engine.new(profile).label(tree).labels_by_element_id
      expect(labels["r1"].value).to eq("see Clause 1")
      expect(labels["r1"].anchor).to eq("anchor-Clause 1")
    end

    it "keeps %self's target marker resolved in embedded anchors" do
      src = anchor_profile.sub(
        'anchor = "anchor-%target_assignment"',
        'anchor = "self-%self"',
      )
      custom = Kaleidl.load_lml(src)
      tree = el("document", "doc", [
                  el("clause", "c1"),
                  el("citation", "r1", target: "c1"),
                ], context: "DocumentContext")
      labels = Kaleidl::Runtime::Engine.new(custom).label(tree).labels_by_element_id
      expect(labels["r1"].anchor).to eq("self-see Clause 1")
    end

    it "assigns no anchor when the labeller declares none" do
      fixture = Kaleidl.load_profile(LADL_MN112A_PROFILE)
      tree = el("document", "doc", [
                  el("clause", "c1", [], context: "ClauseContext"),
                ], context: "DocumentContext")
      result = Kaleidl::Runtime::Engine.new(fixture).label(tree)
      expect(result.labels_by_element_id["c1"].anchor).to be_nil
      expect(result.anchors_by_element_id).to eq({})
    end

    it "assigns no anchor when the anchor pattern is empty" do
      src = anchor_profile.sub('anchor = "clause-%h"', 'anchor = ""')
      custom = Kaleidl.load_lml(src)
      tree = el("document", "doc", [el("clause", "c1")], context: "DocumentContext")
      result = Kaleidl::Runtime::Engine.new(custom).label(tree)
      expect(result.labels_by_element_id["c1"].anchor).to be_nil
      expect(result.anchors_by_element_id).to eq({})
    end

    it "assigns no anchor when the anchor resolves to the empty string" do
      src = anchor_profile.sub(
        'anchor = "anchor-%target_assignment"',
        'anchor = "%target_parent"',
      )
      custom = Kaleidl.load_lml(src)
      tree = el("document", "doc", [
                  el("clause", "c1"),
                  el("citation", "r1", target: "c1"),
                ], context: "DocumentContext")
      result = Kaleidl::Runtime::Engine.new(custom).label(tree)
      expect(result.labels_by_element_id["r1"].anchor).to be_nil
      expect(result.labels_by_element_id["c1"].anchor).to eq("clause-1")
    end
  end

  describe "anchor uniqueness" do
    it "suffixes collisions as base-2, base-3, ... in document order" do
      custom = Kaleidl.load_lml(colliding_profile("x", "y"))
      tree = el("document", "doc", [
                  el("clause", "c1"), el("clause", "c2"), el("clause", "c3")
                ], context: "DocumentContext")
      result = Kaleidl::Runtime::Engine.new(custom).label(tree)
      expect(result.anchors_by_element_id)
        .to eq("c1" => "x", "c2" => "x-2", "c3" => "x-3")
    end

    it "treats a suffixed form as taken when a later base matches it" do
      custom = Kaleidl.load_lml(colliding_profile("x", "x-2"))
      tree = el("document", "doc", [
                  el("clause", "c1"), el("clause", "c2"), el("note", "n1")
                ], context: "DocumentContext")
      result = Kaleidl::Runtime::Engine.new(custom).label(tree)
      expect(result.anchors_by_element_id)
        .to eq("c1" => "x", "c2" => "x-2", "n1" => "x-2-2")
    end

    it "recomputes anchors fresh on every label run" do
      custom = Kaleidl.load_lml(colliding_profile("x", "y"))
      engine = Kaleidl::Runtime::Engine.new(custom)
      first = engine.label(el("document", "doc", [
                                el("clause", "c1"), el("clause", "c2")
                              ], context: "DocumentContext"))
      expect(first.anchors_by_element_id).to eq("c1" => "x", "c2" => "x-2")

      second = engine.label(el("document", "doc", [
                                 el("clause", "c2"),
                               ], context: "DocumentContext"))
      expect(second.anchors_by_element_id).to eq("c2" => "x")
    end
  end

  describe "Result#anchors_by_element_id" do
    let(:custom) { Kaleidl.load_lml(colliding_profile("a-%h", "n-%h")) }

    it "keys anchors by element id and omits elements without an id" do
      tree = el("document", "doc", [
                  el("clause", "c1"),
                  el("clause", nil),
                  el("clause", ""),
                  el("clause", "c2"),
                ], context: "DocumentContext")
      result = Kaleidl::Runtime::Engine.new(custom).label(tree)
      expect(result.anchors_by_element_id).to eq("c1" => "a-1", "c2" => "a-4")
      expect(result.labels_by_element_id.keys).to eq(%w[c1 c2])
      expect(result.anchors_by_element_id.keys).to eq(%w[c1 c2])
    end

    it "keeps a repeated id's first position and takes the last anchor" do
      tree = el("document", "doc", [
                  el("clause", "dup"),
                  el("clause", "other"),
                  el("clause", "dup"),
                ], context: "DocumentContext")
      result = Kaleidl::Runtime::Engine.new(custom).label(tree)
      expect(result.anchors_by_element_id).to eq("dup" => "a-3", "other" => "a-2")
      expect(result.anchors_by_element_id.keys).to eq(%w[dup other])
      expect(result.labels_by_element_id["dup"].value).to eq("Clause 3")
    end
  end

  describe "Label#anchor serialization" do
    it "carries the anchor in the lutaml-model hash and JSON mappings" do
      tree = el("document", "doc", [el("clause", "c1")], context: "DocumentContext")
      label = Kaleidl::Runtime::Engine.new(Kaleidl.load_lml(anchor_profile))
                                      .label(tree).labels_by_element_id["c1"]

      expect(label.anchor).to eq("clause-1")
      expect(label.to_hash["anchor"]).to eq("clause-1")
      expect(JSON.parse(label.to_json)["anchor"]).to eq("clause-1")
      expect(Kaleidl::Label.from_hash(label.to_hash).anchor).to eq("clause-1")
      expect(Kaleidl::Label.from_json(label.to_json).anchor).to eq("clause-1")
    end

    it "includes anchor as null when absent" do
      label = Kaleidl::Label.new(value: "Clause 1", content_element: "c1")
      expect(label.to_hash).to have_key("anchor")
      expect(label.to_hash["anchor"]).to be_nil
      expect(JSON.parse(label.to_json)).to include("anchor" => nil)
      expect(Kaleidl::Label.from_hash(label.to_hash).anchor).to be_nil
      expect(Kaleidl::Label.from_json(label.to_json).anchor).to be_nil
    end
  end
end
