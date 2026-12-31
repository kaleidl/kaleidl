# frozen_string_literal: true

require "spec_helper"

# Incremental relabel (kaleidl/kaleidl-rs#91): `Runtime::Engine#relabel(path,
# subtree)` equals a full `label` of the edited tree — the labels keyed by
# element id, the anchors and the manifest — for every subtree of the
# worked tree (the pure-Ruby reference recomputes the edited tree), and
# chains.
RSpec.describe Kaleidl::Runtime::Engine, "#relabel" do
  def el(type, id, children = [], context: nil, target: nil)
    Kaleidl::ContentElement.new(id: id, type: type, label_context: context,
                                children: children, target: target)
  end

  def golden_tree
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

  let(:profile) { Kaleidl.load_profile(LADL_MN112A_PROFILE) }

  def deep_copy(element)
    Kaleidl::ContentElement.new(
      id: element.id, type: element.type,
      label_context: element.label_context,
      definition: element.definition, number: element.number,
      target: element.target,
      children: element.children.map { |child| deep_copy(child) }
    )
  end

  def clone_with(element, id, children)
    Kaleidl::ContentElement.new(
      id: id, type: element.type, label_context: element.label_context,
      definition: element.definition, number: element.number,
      target: element.target, children: children
    )
  end

  def all_paths(node, prefix = [], out = [])
    out << prefix
    node.children.each_with_index do |child, index|
      all_paths(child, prefix + [index], out)
    end
    out
  end

  def node_at(node, path)
    path.reduce(node) { |current, index| current.children[index] }
  end

  def replace_at(node, path, replacement)
    return replacement if path.empty?

    children = node.children.dup
    children[path.first] = replace_at(children[path.first], path[1..], replacement)
    clone_with(node, node.id, children)
  end

  # The three edits a subtree gets: a child appended, the last child
  # removed, and the subtree replaced unchanged.
  def mutate(node, kind)
    copy = deep_copy(node)
    case kind
    when 0
      template = copy.children.first
      if template
        added = clone_with(template, "#{template.id || 'node'}--added", [])
        copy.add_child(added)
      else
        copy.add_child(el("clause", "new-clause", [], context: "ClauseContext"))
      end
    when 1
      copy.children.pop
    end
    copy
  end

  def labels_of(tree, labels = {})
    Kaleidl::Runtime::Engine.new(profile, labels: labels).label(tree)
  end

  it "relabels every subtree of the worked tree to the full labeling of the edited tree" do
    root = golden_tree
    all_paths(root).each do |path|
      (0..2).each do |kind|
        replaced = mutate(node_at(root, path), kind)
        edited = replace_at(root, path, deep_copy(replaced))
        want = labels_of(edited)

        engine = Kaleidl::Runtime::Engine.new(profile)
        engine.label(root)
        expect(engine.relabel(path, replaced)).to be(engine)
        expect(engine.labels_by_element_id).to eq(want.labels_by_element_id), "#{path.inspect} kind #{kind}"
        expect(engine.anchors_by_element_id).to eq(want.anchors_by_element_id), "#{path.inspect} kind #{kind}"
        expect(engine.manifest).to eq(want.manifest), "#{path.inspect} kind #{kind}"
        expect(engine.result).to be_frozen

        next if kind == 2

        # Chained: a second relabel on the same engine stays equal too.
        twice = mutate(node_at(edited, path), kind.zero? ? 1 : 0)
        edited_twice = replace_at(edited, path, deep_copy(twice))
        want_two = labels_of(edited_twice)
        engine.relabel(path, twice)
        expect(engine.labels_by_element_id).to eq(want_two.labels_by_element_id), "#{path.inspect} twice"
        expect(engine.anchors_by_element_id).to eq(want_two.anchors_by_element_id), "#{path.inspect} twice"
        expect(engine.manifest).to eq(want_two.manifest), "#{path.inspect} twice"
      end
    end
  end

  it "leaves the caller's tree and the previous result untouched" do
    root = golden_tree
    engine = Kaleidl::Runtime::Engine.new(profile)
    original = engine.label(root)
    before = original.labels_by_element_id.dup
    before_children = root.children[0].children.size

    replacement = el("clause", "scope", [
                       el("subclause", "general"),
                       el("subclause", "normative_refs"),
                       el("subclause", "added"),
                     ], context: "ClauseContext")
    engine.relabel([0], replacement)

    expect(root.children[0].children.size).to eq(before_children)
    expect(original.labels_by_element_id).to eq(before)
    expect(engine.labels_by_element_id).not_to eq(before)
    expect(engine.labels_by_element_id["added"].value).to eq("1.3")
  end

  describe "anchors" do
    let(:anchor_profile) do
      Kaleidl.load_yaml(<<~YAML)
        schema: mn112/1
        instances:
        - name: Style
          type: LabelStyle
          properties:
            name: "Anchor collision"
            labellers: [ref: ClauseLabeller]
            contexts: [ref: ClauseContext]
            templates: [ref: ClauseTemplate]
        - name: ClauseContext
          type: LabelContext
          properties: { name: clause }
        - name: ClauseLabeller
          type: Labeller
          properties:
            id: clause_labeller
            context: {ref: ClauseContext}
            type: clause
            sequence: {ref: DecimalNumericSequence}
            template: [ref: ClauseTemplate]
            anchor: "dup"
        - name: ClauseTemplate
          type: LabelTemplate
          properties: { pattern: "%n" }
      YAML
    end

    it "recomputes anchors and collision suffixes like a fresh label" do
      tree = el("document", "doc", %w[c1 c2 c3].map do |id|
        el("clause", id, [], context: "ClauseContext")
      end)
      # Replace the whole document (path []) with a leading extra clause:
      # the extra "dup" shifts every later suffix by one.
      edited = el("document", "doc", [
                    el("clause", "c0", [], context: "ClauseContext"),
                    *%w[c1 c2 c3].map { |id| el("clause", id, [], context: "ClauseContext") },
                  ])
      want = Kaleidl::Runtime::Engine.new(anchor_profile).label(edited)

      engine = Kaleidl::Runtime::Engine.new(anchor_profile)
      engine.label(tree)
      engine.relabel([], edited)

      expect(want.anchors_by_element_id).to eq(
        "c0" => "dup", "c1" => "dup-2", "c2" => "dup-3", "c3" => "dup-4"
      )
      expect(engine.anchors_by_element_id).to eq(want.anchors_by_element_id)
      expect(engine.labels_by_element_id).to eq(want.labels_by_element_id)
      expect(engine.labels_by_element_id["c1"].anchor).to eq("dup-2")
    end

    it "recomputes target-derived anchors like a fresh label" do
      target_profile = Kaleidl.load_yaml(<<~YAML)
        schema: mn112/1
        instances:
        - name: Style
          type: LabelStyle
          properties:
            name: "Target anchors"
            labellers: [ref: ClauseLabeller, ref: RefLabeller]
            contexts: [ref: DocContext]
            templates: [ref: ClauseTemplate, ref: ClauseGlobalTemplate, ref: RefTemplate]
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
        - name: RefLabeller
          type: Labeller
          properties:
            id: ref_labeller
            context: {ref: DocContext}
            type: ref
            template: [ref: RefTemplate]
            anchor: "ref-%target_h-%target-self-%self"
        - name: ClauseTemplate
          type: LabelTemplate
          properties: { pattern: "%n" }
        - name: ClauseGlobalTemplate
          type: LabelTemplate
          properties: { pattern: "Clause %n" }
        - name: RefTemplate
          type: LabelTemplate
          properties: { pattern: "%target" }
      YAML
      tree = el("document", "doc", [
                  el("clause", "c1"), el("clause", "c2"),
                  el("ref", "r1", [], target: "c1"),
                ], context: "DocContext")
      edited = el("document", "doc", [
                    el("clause", "c0"), el("clause", "c1"), el("clause", "c2"),
                    el("ref", "r1", [], target: "c1"),
                  ], context: "DocContext")
      want = Kaleidl::Runtime::Engine.new(target_profile).label(edited)
      expect(want.labels_by_element_id["r1"].anchor).to eq("ref-2-Clause 2-self-Clause 2")

      engine = Kaleidl::Runtime::Engine.new(target_profile)
      engine.label(tree)
      engine.relabel([], edited)
      expect(engine.labels_by_element_id).to eq(want.labels_by_element_id)
      expect(engine.anchors_by_element_id).to eq(want.anchors_by_element_id)

      # Retarget r1 (path [3] in the edited tree) at c2.
      retargeted = el("ref", "r1", [], target: "c2")
      edited_twice = el("document", "doc", [
                          el("clause", "c0"), el("clause", "c1"), el("clause", "c2"),
                          retargeted,
                        ], context: "DocContext")
      want_two = Kaleidl::Runtime::Engine.new(target_profile).label(edited_twice)
      expect(want_two.labels_by_element_id["r1"].anchor).to eq("ref-3-Clause 3-self-Clause 3")

      engine.relabel([3], retargeted)
      expect(engine.labels_by_element_id).to eq(want_two.labels_by_element_id)
      expect(engine.anchors_by_element_id).to eq(want_two.anchors_by_element_id)
    end
  end

  describe "refusals" do
    it "refuses a relabel before a label" do
      expect { Kaleidl::Runtime::Engine.new(profile).relabel([0], el("clause", "c1")) }
        .to raise_error(Kaleidl::Error, /relabel requires a completed label/)
    end

    it "refuses a relabel after label_report (no completed label session)" do
      root = el("document", "doc", [el("clause", "c1")],
                context: "DocumentContext")
      engine = Kaleidl::Runtime::Engine.new(profile)
      engine.label_report(root)
      expect { engine.relabel([], root) }
        .to raise_error(Kaleidl::Error, /relabel requires a completed label/)
    end

    it "refuses a path the labeled tree does not have" do
      root = el("document", "doc", [el("clause", "c1")],
                context: "DocumentContext")
      engine = Kaleidl::Runtime::Engine.new(profile)
      engine.label(root)
      expect { engine.relabel([99], el("clause", "x")) }
        .to raise_error(Kaleidl::Error, /not in the labeled tree/)
      expect { engine.relabel([0, 0], el("clause", "x")) }
        .to raise_error(Kaleidl::Error, /not in the labeled tree/)
    end

    it "takes the path as an Array of non-negative child indices" do
      root = el("document", "doc", [el("clause", "c1")],
                context: "DocumentContext")
      engine = Kaleidl::Runtime::Engine.new(profile)
      engine.label(root)
      expect { engine.relabel("0", el("clause", "x")) }
        .to raise_error(Kaleidl::Error, /Array of child indices/)
      expect { engine.relabel([0.5], el("clause", "x")) }
        .to raise_error(Kaleidl::Error, /Array of child indices/)
      expect { engine.relabel([-1], el("clause", "x")) }
        .to raise_error(Kaleidl::Error, /must not be negative/)
    end

    it "takes the subtree as a ContentElement" do
      root = el("document", "doc", [el("clause", "c1")],
                context: "DocumentContext")
      engine = Kaleidl::Runtime::Engine.new(profile)
      engine.label(root)
      expect { engine.relabel([0], "not an element") }
        .to raise_error(Kaleidl::Error, /ContentElement/)
    end
  end
end
