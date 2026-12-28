# frozen_string_literal: true

require "spec_helper"

# Cross-references (kaleidl/kaleidl-rs#103): a collection is one content
# tree, and any element may name a `target` — the id of another element
# of the same tree — whose label its template renders through the
# `%target` placeholders (`%target`, `%target_assignment`, `%target_h`,
# `%target_parent`). The placeholders resolve after the whole walk has
# labeled every element: forward references and references across a
# collection's parts work the same way.
RSpec.describe "cross-references (kaleidl/kaleidl-rs#103)" do
  let(:profile) { Kaleidl.load_lml(collection_profile) }

  let(:collection_profile) do
    <<~LML
      instance CollectionStyle < LabelStyle {
        name = "Collection"
        labellers = [PartLabeller, ClauseLabeller, CitationLabeller, CrossCitationLabeller, FormsLabeller]
        contexts = [CollectionContext, PartContext]
        templates = [PartLabelTemplate, ClauseLabelTemplate, ClauseGlobalLabelTemplate, CitationLabelTemplate, CrossCitationLabelTemplate, FormsLabelTemplate]
        sequences = [DecimalNumericSequence]
      }

      LabelContext "CollectionContext" {
        name = "collection"
      }

      LabelContext "PartContext" {
        name = "part"
        parent = ref:(CollectionContext)
      }

      LabelTemplate "PartLabelTemplate" {
        pattern = "Part %n"
      }

      Labeller "PartLabeller" {
        id = "part_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(CollectionContext)
        type = "part"
        template = ref:(PartLabelTemplate)
      }

      LabelTemplate "ClauseLabelTemplate" {
        pattern = "%pn.%n"
      }

      LabelTemplate "ClauseGlobalLabelTemplate" {
        pattern = "Clause %pn.%n"
      }

      Labeller "ClauseLabeller" {
        id = "clause_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(PartContext)
        parent = ref:(PartLabeller)
        type = "clause"
        template = ref:(ClauseLabelTemplate)
        global_template = ref:(ClauseGlobalLabelTemplate)
      }

      LabelTemplate "CitationLabelTemplate" {
        pattern = "see %target"
      }

      Labeller "CitationLabeller" {
        id = "citation_labeller"
        context = ref:(PartContext)
        type = "citation"
        template = ref:(CitationLabelTemplate)
      }

      LabelTemplate "CrossCitationLabelTemplate" {
        pattern = "see %target of %target_parent"
      }

      Labeller "CrossCitationLabeller" {
        id = "cross_citation_labeller"
        context = ref:(PartContext)
        type = "cross_citation"
        template = ref:(CrossCitationLabelTemplate)
      }

      LabelTemplate "FormsLabelTemplate" {
        pattern = "%target|%target_assignment|%target_h|%target_parent"
      }

      Labeller "FormsLabeller" {
        id = "forms_labeller"
        context = ref:(PartContext)
        type = "forms_citation"
        template = ref:(FormsLabelTemplate)
      }
    LML
  end

  def el(type, id)
    Kaleidl::ContentElement.new(type: type, id: id)
  end

  def citation(type, id, target)
    Kaleidl::ContentElement.new(type: type, id: id, target: target)
  end

  def part(id, children)
    Kaleidl::ContentElement.new(type: "part", id: id,
      label_context: "PartContext", children: children)
  end

  def collection
    clause_with_citations = el("clause", "p1_c2").tap do |clause|
      clause.children = [
        citation("citation", "p1_cit", "p2_c1"),
        citation("forms_citation", "p1_forms", "p2_c2"),
      ]
    end
    citing_clause = el("clause", "p2_c2").tap do |clause|
      clause.children = [citation("cross_citation", "p2_cit", "p1_c2")]
    end
    Kaleidl::ContentElement.new(type: "collection", id: "coll",
      label_context: "CollectionContext", children: [
        part("p1", [el("clause", "p1_c1"), clause_with_citations]),
        part("p2", [el("clause", "p2_c1"), citing_clause]),
      ])
  end

  def label_of(engine, id)
    engine.result.labels_by_element_id.fetch(id) do
      raise "no label for #{id}"
    end
  end

  describe "a collection is one tree and a citation renders its target's label" do
    it "labels parts, clauses, and citations" do
      engine = Kaleidl::Runtime::Engine.new(profile)
      engine.label(collection)

      # The parts and clauses number per part, the tree's own contexts
      # doing the scoping — no collection concept in the engine.
      expect(label_of(engine, "p1").value).to eq("Part 1")
      expect(label_of(engine, "p2").value).to eq("Part 2")
      expect(label_of(engine, "p1_c1").value).to eq("1.1")
      expect(label_of(engine, "p1_c1").reference).to eq("Clause 1.1")
      expect(label_of(engine, "p2_c1").value).to eq("2.1")
      expect(label_of(engine, "p2_c1").reference).to eq("Clause 2.1")

      # `%target` is the target's reference form; the target is later in
      # the walk (a forward reference).
      expect(label_of(engine, "p1_cit").value).to eq("see Clause 2.1")
      expect(label_of(engine, "p1_forms").value)
        .to eq("Clause 2.2|2.2|2.2|Part 2")
      # `%target_parent` is the global label of the target's carrier: the
      # "of Part 1" of a reference into another part.
      expect(label_of(engine, "p2_cit").value).to eq("see Clause 1.2 of Part 1")
    end
  end

  describe "target references chain and resolve recursively" do
    it "expands a citation of a citation" do
      p1 = part("p1", [
        el("clause", "p1_c1"),
        el("clause", "p1_c2"),
        citation("citation", "first", "p1_c2"),
        citation("citation", "second", "first"),
      ])
      tree = Kaleidl::ContentElement.new(type: "collection", id: "coll",
        label_context: "CollectionContext", children: [p1])
      engine = Kaleidl::Runtime::Engine.new(profile)
      engine.label(tree)

      expect(label_of(engine, "first").value).to eq("see Clause 1.2")
      expect(label_of(engine, "second").value).to eq("see see Clause 1.2")
    end

    it "resolves a duplicated target id to the last entry" do
      tree = Kaleidl::ContentElement.new(type: "collection", id: "coll",
        label_context: "CollectionContext", children: [
          part("p1", [
            el("clause", "dup"),
            el("clause", "dup"),
            citation("citation", "c", "dup"),
          ]),
        ])
      engine = Kaleidl::Runtime::Engine.new(profile)
      engine.label(tree)

      expect(label_of(engine, "dup").value).to eq("1.2")
      expect(label_of(engine, "c").value).to eq("see Clause 1.2")
    end
  end

  describe "target errors name the problem" do
    def collection_with(children)
      Kaleidl::ContentElement.new(type: "collection", id: "coll",
        label_context: "CollectionContext", children: children)
    end

    it "rejects a target id that names no labeled element" do
      tree = collection_with([
        part("p1", [citation("citation", "c", "absent")]),
      ])
      engine = Kaleidl::Runtime::Engine.new(profile)
      expect { engine.label(tree) }
        .to raise_error(Kaleidl::ResolutionError,
          'target reference names no labeled element: "absent"')
    end

    it "rejects a target placeholder on an element that carries no target" do
      tree = collection_with([
        part("p1", [citation("citation", "c", nil)]),
      ])
      engine = Kaleidl::Runtime::Engine.new(profile)
      expect { engine.label(tree) }
        .to raise_error(Kaleidl::ResolutionError,
          'template "see %target" uses %target but the element has no target')
    end

    it "rejects a cycle through two citations" do
      tree = collection_with([
        part("p1", [
          citation("citation", "a", "b"),
          citation("citation", "b", "a"),
        ]),
      ])
      engine = Kaleidl::Runtime::Engine.new(profile)
      expect { engine.label(tree) }
        .to raise_error(Kaleidl::ResolutionError,
          /cyclic target reference through element/)
    end

    it "rejects %target_h on a target that carries no hierarchical label" do
      tree = collection_with([
        part("p1", [
          citation("citation", "seqless", "p1_c1"),
          el("clause", "p1_c1"),
          citation("forms_citation", "f", "seqless"),
        ]),
      ])
      engine = Kaleidl::Runtime::Engine.new(profile)
      expect { engine.label(tree) }
        .to raise_error(Kaleidl::ResolutionError,
          'template uses %target_h but the target element "seqless" ' \
          "has no hierarchical label")
    end
  end

  describe "%target_parent" do
    let(:profile) do
      Kaleidl.load_lml(<<~LML)
        instance CarrierlessStyle < LabelStyle {
          name = "Carrierless"
          labellers = [ClauseLabeller, RefLabeller]
          contexts = [DocumentContext]
          templates = [ClauseLabelTemplate, RefLabelTemplate]
          sequences = [DecimalNumericSequence]
        }

        LabelContext "DocumentContext" { name = "document" }

        LabelTemplate "ClauseLabelTemplate" { pattern = "%n" }

        Labeller "ClauseLabeller" {
          id = "clause_labeller"
          sequence = ref:(DecimalNumericSequence)
          context = ref:(DocumentContext)
          type = "clause"
          template = ref:(ClauseLabelTemplate)
        }

        LabelTemplate "RefLabelTemplate" { pattern = "[%target_parent]" }

        Labeller "RefLabeller" {
          id = "ref_labeller"
          context = ref:(DocumentContext)
          type = "ref"
          template = ref:(RefLabelTemplate)
        }
      LML
    end

    it "renders empty when the target has no carrier" do
      tree = Kaleidl::ContentElement.new(type: "document", id: "doc",
        label_context: "DocumentContext", children: [
          el("clause", "c1"),
          citation("ref", "r", "c1"),
        ])
      engine = Kaleidl::Runtime::Engine.new(profile)
      engine.label(tree)
      expect(label_of(engine, "r").value).to eq("[]")
    end
  end
end
