# frozen_string_literal: true

require "spec_helper"

# An element's explicit `number` (an author's `number="3bis"` or
# `number="0"`): the engine uses it as the sequence value and chains it
# into the descendants' hierarchical labels; an all-digit number moves
# the counter, any other leaves it alone.
RSpec.describe "explicit element numbers" do
  def el(type, id, children = [], context: nil, number: nil)
    Kaleidl::ContentElement.new(id: id, type: type, label_context: context,
                                number: number, children: children)
  end

  let(:labels) do
    root = el("document", "doc", [
                el("clause", "c0", context: "ClauseContext", number: "0"),
                el("clause", "c1", context: "ClauseContext"),
                el("clause", "c2", context: "ClauseContext"),
                el("clause", "c3", context: "ClauseContext"),
                el("clause", "c3bis", [el("subclause", "c3bis_1", context: "ClauseContext")],
                   context: "ClauseContext", number: "3bis"),
                el("clause", "c4", context: "ClauseContext"),
                el("clause", "c10", context: "ClauseContext", number: "10"),
                el("clause", "c11", context: "ClauseContext"),
              ], context: "DocumentContext")
    Kaleidl::Runtime::Engine.new(Kaleidl.load_profile(LADL_MN112A_PROFILE))
                            .label(root).labels_by_element_id
  end

  it "uses the explicit number verbatim and moves the counter on digits" do
    ids = %w[c0 c1 c2 c3 c3bis c4 c10 c11]
    expect(ids.map { |id| labels[id].sequence_value })
      .to eq(%w[0 1 2 3 3bis 4 10 11])
    expect(labels["c3bis_1"].hierarchical).to eq("3bis.1")
    expect(labels["c3bis"].position).to be_nil
    expect(labels["c4"].position).to eq(4)
    expect(labels["c11"].position).to eq(11)
  end
end
