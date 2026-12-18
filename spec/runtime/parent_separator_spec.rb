# frozen_string_literal: true

require "spec_helper"

# MN 112 Labeller#parent_separator: the separator written between the
# parent labeller's hierarchical path and this labeller's own value,
# overriding the parent's hierarchical_separator — so a subfigure joins
# "1-1" while subclauses keep the default dot.
RSpec.describe "parent separator" do
  let(:profile_text) do
    <<~LML
      LabelStyle "ParentSeparatorStyle" {
        name = "Parent Separator Style"
        definition "Labeller#parent_separator: assets join their parent's path with a hyphen."
        labellers = ["id:figure_labeller", "id:subfigure_labeller"]
        sequences = [DecimalNumericSequence]
        templates = [PlainTemplate, AssetTemplate, PathTemplate]
        contexts = [DocumentContext]
      }

      LabelContext "DocumentContext" {
        name = "document"
      }

      LabelTemplate "PlainTemplate" {
        pattern = "%n"
      }

      LabelTemplate "AssetTemplate" {
        pattern = "%pn-%n"
      }

      LabelTemplate "PathTemplate" {
        pattern = "%h"
      }

      Labeller "FigureLabeller" {
        id = "figure_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(DocumentContext)
        type = "figure"
        template = ref:(PlainTemplate)
      }

      Labeller "SubfigureLabeller" {
        id = "subfigure_labeller"
        sequence = ref:(DecimalNumericSequence)
        context = ref:(DocumentContext)
        parent = ref:(FigureLabeller)
        type = "subfigure"
        template = ref:(AssetTemplate)
        global_template = ref:(PathTemplate)
        parent_separator = "-"
      }
    LML
  end

  def el(type, id, children = [], context: nil)
    Kaleidl::ContentElement.new(id: id, type: type, label_context: context,
                                children: children)
  end

  let(:tree) do
    el("document", "doc", [
         el("figure", "f1", [el("subfigure", "f1a"), el("subfigure", "f1b")]),
         el("figure", "f2"),
       ], context: "DocumentContext")
  end

  it "joins a subfigure to its parent with the labeller's parent_separator" do
    profile = Kaleidl::ProfileLoader.load_lml(profile_text)
    labels = Kaleidl::Runtime::Engine.new(profile)
      .label(tree).labels_by_element_id
    values = labels.transform_values(&:value)

    expect(values).to include(
      "f1" => "1", "f1a" => "1-1", "f1b" => "1-2", "f2" => "2"
    )
    expect(labels["f1a"].hierarchical).to eq("1-1")
    expect(labels["f1a"].global_value).to eq("1-1")
  end
end
