# frozen_string_literal: true

require "spec_helper"
require "json"

# The JSON-LD label manifest (kaleidl/kaleidl#134, schema
# kaleidl-label-manifest-jsonld/1): the deterministic JSON-LD projection
# of the label manifest — one ElementLabel per manifest entry, in the
# manifest's order and under its rules, in a fixed key order.
RSpec.describe "the JSON-LD label manifest (kaleidl/kaleidl#134)" do
  let(:profile) { Kaleidl.load_profile(LADL_MN112A_PROFILE) }

  def el(type, id, children = [], context: nil, target: nil)
    Kaleidl::ContentElement.new(id: id, type: type, label_context: context,
                                children: children, target: target)
  end

  # The worked golden tree (the relabel spec's tree): clauses with
  # subclauses, figures, tables, formulas, lists, notes, examples and
  # annexes.
  let(:golden_tree) do
    el("document", "doc", [
         el("clause", "scope", [
              el("subclause", "general"),
              el("subclause", "normative_refs"),
            ], context: "ClauseContext"),
         el("clause", "terms", [
              el("subclause", "terms_general"),
              el("subclause", "defined_terms", [
                   el("subclause", "term_def_subclause"),
                   el("figure", "fig_flow"),
                 ]),
            ], context: "ClauseContext"),
         el("clause", "requirements", [
              el("figure", "fig_arch"),
              el("table", "tab_params"),
              el("formula", "form_load"),
              el("list", "list_config", [
                   el("list_item_ordered_level1", "li_a"),
                   el("list_item_ordered_level1", "li_b"),
                 ], context: "ListContext"),
              el("note", "note_single"),
            ], context: "ClauseContext"),
         el("clause", "compliance", [
              el("example", "example_1"),
              el("example", "example_2"),
              el("example", "example_3"),
            ], context: "ClauseContext"),
         el("annex", "annex_a", [
              el("clause", "annex_a_intro", [
                   el("figure", "fig_a1", [
                        el("subfigure", "fig_a1_a"),
                        el("subfigure", "fig_a1_b"),
                      ]),
                   el("table", "tab_a1"),
                   el("formula", "form_a1"),
                   el("list", "list_a1", [el("list_item_ordered_level1", "li_c")],
                     context: "ListContext"),
                 ], context: "AnnexClauseContext"),
              el("clause", "annex_a_spec", []),
            ], context: "AnnexContext"),
         el("annex", "annex_b", []),
       ], context: "DocumentContext")
  end

  let(:result) { Kaleidl::Runtime::Engine.new(profile).label(golden_tree) }
  let(:jsonld) { result.manifest_jsonld }

  let(:entry_keys) do
    %w[@type element assignment reference hierarchical sequence_value
       position labeller_id anchor]
  end

  describe "Result#manifest_jsonld" do
    it "emits the fixed envelope: @context, @type, schema, labels, in order" do
      expect(jsonld.keys).to eq(%w[@context @type schema labels])
      expect(jsonld["@context"].keys).to eq(%w[@vocab labels])
      expect(jsonld["@context"]["@vocab"]).to eq("https://www.kaleidl.org/ns#")
      expect(jsonld["@context"]["labels"]).to eq("@container" => "@list")
      expect(jsonld["@type"]).to eq("LabelManifest")
      expect(jsonld["schema"]).to eq("kaleidl-label-manifest-jsonld/1")
      expect(jsonld["schema"]).to eq(Kaleidl::Runtime::Result::MANIFEST_JSONLD_SCHEMA)
      expect(jsonld["@context"]["@vocab"]).to eq(Kaleidl::Runtime::Result::MANIFEST_JSONLD_VOCAB)
    end

    it "projects the golden-tree manifest entry for entry, in manifest order" do
      manifest = result.manifest
      expect(manifest.keys).to include("scope", "general", "fig_arch", "annex_a", "fig_a1_a")
      expect(jsonld["labels"].map { |entry| entry["element"] }).to eq(manifest.keys)

      manifest.each_with_index do |(id, record), index|
        entry = jsonld["labels"][index]
        expect(entry.keys).to eq(entry_keys), id
        expect(entry["@type"]).to eq("ElementLabel")
        expect(entry["element"]).to eq(id)
        expect(entry.except("@type", "element")).to eq(record)
      end
    end

    it "carries anchor in every entry, null when the labeller declares none" do
      expect(jsonld["labels"]).to all(have_key("anchor"))
      expect(jsonld["labels"].map { |entry| entry["anchor"] }).to all(be_nil)
    end

    it "follows the manifest's id rules: omits id-less elements, keeps a repeated id's first position with its last label" do
      tree = el("document", "doc", [
                  el("clause", "dup"),
                  el("clause", nil),
                  el("clause", "other"),
                  el("clause", ""),
                  el("clause", "dup"),
                ], context: "DocumentContext")
      labels = Kaleidl::Runtime::Engine.new(profile).label(tree).manifest_jsonld["labels"]
      expect(labels.map { |entry| entry["element"] }).to eq(%w[dup other])
      expect(labels.map { |entry| entry["assignment"] }).to eq(["Clause 5", "Clause 3"])
    end

    it "emits the envelope with an empty labels array for an empty manifest" do
      expected = {
        "@context" => {
          "@vocab" => "https://www.kaleidl.org/ns#",
          "labels" => { "@container" => "@list" },
        },
        "@type" => "LabelManifest",
        "schema" => "kaleidl-label-manifest-jsonld/1",
        "labels" => [],
      }
      expect(Kaleidl::Runtime::Result.new.manifest_jsonld).to eq(expected)
      expect(Kaleidl::Runtime::Result.new.manifest_jsonld.keys)
        .to eq(%w[@context @type schema labels])

      engine = Kaleidl::Runtime::Engine.new(profile)
      engine.label(el("document", "doc", [], context: "DocumentContext"))
      expect(engine.manifest).to eq({})
      expect(engine.manifest_jsonld).to eq(expected)
    end
  end

  describe "Result#manifest_jsonld_json" do
    it "serializes a single-entry manifest byte-for-byte as pretty JSON with a trailing newline" do
      tree = el("document", "doc",
                [el("clause", "c1", [], context: "ClauseContext")],
                context: "DocumentContext")
      json = Kaleidl::Runtime::Engine.new(profile).label(tree).manifest_jsonld_json
      expect(json).to eq(<<~JSON)
        {
          "@context": {
            "@vocab": "https://www.kaleidl.org/ns#",
            "labels": {
              "@container": "@list"
            }
          },
          "@type": "LabelManifest",
          "schema": "kaleidl-label-manifest-jsonld/1",
          "labels": [
            {
              "@type": "ElementLabel",
              "element": "c1",
              "assignment": "Clause 1",
              "reference": "Clause 1",
              "hierarchical": "1",
              "sequence_value": "1",
              "position": 1,
              "labeller_id": "clause_labeller",
              "anchor": null
            }
          ]
        }
      JSON
    end

    it "serializes the golden-tree manifest with the fixed key order and a trailing newline" do
      json = result.manifest_jsonld_json
      expect(json).to end_with("\n")
      expect(json).to start_with(<<~JSON)
        {
          "@context": {
            "@vocab": "https://www.kaleidl.org/ns#",
            "labels": {
              "@container": "@list"
            }
          },
          "@type": "LabelManifest",
          "schema": "kaleidl-label-manifest-jsonld/1",
          "labels": [
            {
              "@type": "ElementLabel",
              "element": "scope",
      JSON
      expect(JSON.parse(json)).to eq(jsonld)
      expect(JSON.parse(json)["labels"].map(&:keys)).to all(eq(entry_keys))
    end

    it "serializes an empty manifest as the envelope with an inline empty labels array" do
      expect(Kaleidl::Runtime::Result.new.manifest_jsonld_json).to eq(<<~JSON)
        {
          "@context": {
            "@vocab": "https://www.kaleidl.org/ns#",
            "labels": {
              "@container": "@list"
            }
          },
          "@type": "LabelManifest",
          "schema": "kaleidl-label-manifest-jsonld/1",
          "labels": []
        }
      JSON
    end
  end

  describe "anchors in the JSON-LD manifest" do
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
      entries = Kaleidl::Runtime::Engine.new(anchor_profile).label(tree)
        .manifest_jsonld["labels"]
      expect(entries.map { |entry| [entry["element"], entry["anchor"]] })
        .to eq([["c1", "clause-1"], ["c2", "clause-2"], ["n1", nil]])
      expect(entries).to all(have_key("anchor"))
    end
  end

  describe "Engine JSON-LD manifest output" do
    it "exposes the last run's JSON-LD manifest and its JSON form" do
      engine = Kaleidl::Runtime::Engine.new(profile)
      labeled = engine.label(golden_tree)
      expect(engine.manifest_jsonld).to eq(labeled.manifest_jsonld)
      expect(engine.manifest_jsonld_json).to eq(labeled.manifest_jsonld_json)
    end
  end
end
