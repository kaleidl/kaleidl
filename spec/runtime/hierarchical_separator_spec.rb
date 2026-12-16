# frozen_string_literal: true

require "spec_helper"

# MN 112 "Hierarchical paths": Labeller#hierarchical_separator and the
# %h hierarchical-path placeholder. A lettered top-level part whose
# decimal clause chain follows a space and chains with dots — "A",
# "A 1", "A 1.1".
RSpec.describe "hierarchical separator and %h" do
  let(:profile_text) do
    <<~YAML
      schema: mn112/1
      instances:
      - name: MixedJoinLabelStyle
        type: LabelStyle
        properties:
          name: Mixed Join Label Style
          definition: A lettered-part scheme with a mixed ancestor join.
          labellers:
          - id:part_labeller
          - id:clause_labeller
          sequences:
          - ref: AlphaUpperNumericSequence
          - ref: DecimalNumericSequence
          templates:
          - ref: PartTemplate
          - ref: ClauseTemplate
          contexts:
          - ref: DocumentContext
      - name: DocumentContext
        type: LabelContext
        properties:
          name: document
          definition: Top-level document context
      - name: PartTemplate
        type: LabelTemplate
        properties:
          pattern: "%n"
      - name: ClauseTemplate
        type: LabelTemplate
        properties:
          pattern: "%h"
      - name: PartLabeller
        type: Labeller
        properties:
          id: part_labeller
          sequence:
            ref: AlphaUpperNumericSequence
          context:
            ref: DocumentContext
          type: part
          template:
          - ref: PartTemplate
          hierarchical_separator: " "
      - name: ClauseLabeller
        type: Labeller
        properties:
          id: clause_labeller
          sequence:
            ref: DecimalNumericSequence
          context:
            ref: DocumentContext
          parent:
            ref: PartLabeller
          type: clause
          template:
          - ref: ClauseTemplate
    YAML
  end

  let(:lml_profile_text) do
    <<~LML
      LabelStyle "MixedJoinLabelStyle" {
        name = "Mixed Join Label Style"
        labellers = [
          "id:part_labeller",
          "id:clause_labeller"
        ]
        sequences = [
          AlphaUpperNumericSequence,
          DecimalNumericSequence
        ]
        templates = [
          PartTemplate,
          ClauseTemplate
        ]
        contexts = [
          DocumentContext
        ]
      }

      LabelContext "DocumentContext" {
        name = "document"
      }

      LabelTemplate "PartTemplate" {
        pattern = "%n"
      }

      LabelTemplate "ClauseTemplate" {
        pattern = "%h"
      }

      Labeller "PartLabeller" {
        id = "part_labeller"
        sequence = ref:(AlphaUpperNumericSequence)
        context = ref:(DocumentContext)
        type = "part"
        template = ref:(PartTemplate)
        hierarchical_separator = " "
      }

      Labeller "ClauseLabeller" {
        id = "clause_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(DocumentContext)
        parent = ref:(PartLabeller)
        type = "clause"
        template = ref:(ClauseTemplate)
      }
    LML
  end

  def el(type, id, children = [], context: nil)
    Kaleidl::ContentElement.new(id: id, type: type, label_context: context,
                                children: children)
  end

  let(:tree) do
    el("document", "doc", [
         el("part", "part_a", [
              el("clause", "a1", [el("clause", "a1a"), el("clause", "a1b")]),
              el("clause", "a2"),
            ]),
         el("part", "part_b", [el("clause", "b1")]),
       ], context: "DocumentContext")
  end

  it "joins the lettered part to its clause chain with a space, then dots" do
    profile = Kaleidl::ProfileLoader.load_yaml(profile_text)
    labels = Kaleidl::Runtime::Engine.new(profile).label(tree).labels_by_element_id
    values = labels.transform_values(&:value)

    expect(values).to include(
      "part_a" => "A", "a1" => "A 1", "a1a" => "A 1.1", "a1b" => "A 1.2",
      "a2" => "A 2", "part_b" => "B", "b1" => "B 1"
    )
    expect(labels["a1a"].hierarchical).to eq("A 1.1")
  end

  it "defaults the separator to a full stop when the labeller declares none" do
    profile = Kaleidl::ProfileLoader.load_yaml(
      profile_text.sub('hierarchical_separator: " "', ""),
    )
    labels = Kaleidl::Runtime::Engine.new(profile).label(tree).labels_by_element_id
    expect(labels["a1"].value).to eq("A.1")
    expect(labels["a1a"].value).to eq("A.1.1")
  end

  it "loads the same separator from the LML realization" do
    profile = Kaleidl::ProfileLoader.load_lml(lml_profile_text)
    labels = Kaleidl::Runtime::Engine.new(profile).label(tree).labels_by_element_id
    expect(labels["a1"].value).to eq("A 1")
    expect(labels["a1a"].value).to eq("A 1.1")
    expect(labels["a1a"].hierarchical).to eq("A 1.1")
  end
end
