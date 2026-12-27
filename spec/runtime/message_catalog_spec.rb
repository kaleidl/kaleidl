# frozen_string_literal: true

require "spec_helper"

# MN 112 label catalogs: catalog values are Fluent message patterns
# resolved by the rhoella engine. Plain values stay plain words;
# designations that need engine values carry `{ $n }`, `{ $pn }`,
# `{ $parent }` and `{ $self }` placeables bound from the labeller
# bindings. Language selection is catalog selection: the host hands
# the message catalog for its language, the profile stays unchanged.
RSpec.describe "Fluent message catalogs" do
  def el(type, id, children = [], context: nil)
    Kaleidl::ContentElement.new(id: id, type: type, label_context: context,
      children: children)
  end

  let(:tree) do
    el("document", "doc", [
      el("clause", "c1", [
        el("subclause", "e1", [el("note", "e1_n1")], context: "TermEntryContext"),
      ], context: "ClauseContext"),
    ], context: "DocumentContext")
  end

  let(:profile) { Kaleidl.load_profile(LADL_MN112A_PROFILE) }

  it "renders the English default catalog unchanged" do
    result = Kaleidl::Runtime::Engine.new(profile).label(tree)
    label = result.labels_by_element_id["e1_n1"]
    expect(label.value).to eq("Note 1 to entry")
    expect(label.global_value).to eq("1.1, Note 1 to entry")
  end

  it "renders the French catalog message, whose structure embeds the parent" do
    result = Kaleidl::Runtime::Engine.new(profile, labels: {
      "note_to_entry" => "Note { $n } à l'article",
      "note_to_entry_xref" => "Note { $n } à l'article { $parent }",
    }).label(tree)
    label = result.labels_by_element_id["e1_n1"]
    expect(label.value).to eq("Note 1 à l'article")
    expect(label.global_value).to eq("Note 1 à l'article 1.1")
  end

  it "resolves plain word messages unchanged" do
    tree = el("document", "doc", [el("clause", "c1")], context: "DocumentContext")
    result = Kaleidl::Runtime::Engine.new(profile, labels: {
      "clause" => "Article",
    }).label(tree)
    expect(result.labels_by_element_id["c1"].value).to eq("Article 1")
  end

  it "wraps catalog rendering failures as resolution errors" do
    broken = el("document", "doc", [el("clause", "c1")], context: "DocumentContext")
    expect {
      Kaleidl::Runtime::Engine.new(profile, labels: {
        "clause" => "Article { nowhere_message }",
      }).label(broken)
    }.to raise_error(Kaleidl::ResolutionError, /{clause}.*failed to render/)
  end

  it "raises a resolution error on cyclic catalog message references" do
    broken = el("document", "doc", [el("clause", "c1")], context: "DocumentContext")
    expect {
      Kaleidl::Runtime::Engine.new(profile, labels: {
        "clause" => "{ other }",
        "other" => "{ clause }",
      }).label(broken)
    }.to raise_error(Kaleidl::ResolutionError, /cyclic/)
  end

  # The label of the Nth clause of an N-clause document — the catalog
  # variant text, with the template's own " %n" suffix trimmed.
  def clause_variant_at(position, catalog)
    children = (1..position).map { |i| el("clause", "c#{i}") }
    tree = el("document", "doc", children, context: "DocumentContext")
    value = Kaleidl::Runtime::Engine.new(profile, labels: catalog)
      .label(tree).labels_by_element_id["c#{position}"].value
    value.sub(/ \d+\z/, "")
  end

  it "selects the CLDR cardinal plural category of the catalog locale" do
    catalog = {
      "_locale" => "ru",
      "clause" => "{ $n -> [one] { $n } пункт [few] { $n } пункта *[many] { $n } пунктов }",
    }
    expect(clause_variant_at(1, catalog)).to eq("1 пункт")
    expect(clause_variant_at(2, catalog)).to eq("2 пункта")
    expect(clause_variant_at(5, catalog)).to eq("5 пунктов")
    expect(clause_variant_at(11, catalog)).to eq("11 пунктов")
    expect(clause_variant_at(21, catalog)).to eq("21 пункт")
  end

  it "matches an exact selector key before the plural category" do
    catalog = {
      "clause" => "{ $n -> [1] first [one] { $n } item *[other] { $n } items }",
    }
    expect(clause_variant_at(1, catalog)).to eq("first")
    expect(clause_variant_at(2, catalog)).to eq("2 items")
  end

  it "classifies Arabic through its CLDR categories" do
    catalog = {
      "_locale" => "ar",
      "clause" => "{ $n -> [one] o [two] t [few] { $n } f [many] { $n } m *[other] { $n } x }",
    }
    expect(clause_variant_at(1, catalog)).to eq("o")
    expect(clause_variant_at(2, catalog)).to eq("t")
    expect(clause_variant_at(3, catalog)).to eq("3 f")
    expect(clause_variant_at(11, catalog)).to eq("11 m")
    expect(clause_variant_at(100, catalog)).to eq("100 x")
  end

  it "renders message references inside catalog messages" do
    tree = el("document", "doc", [el("clause", "c1")], context: "DocumentContext")
    result = Kaleidl::Runtime::Engine.new(profile, labels: {
      "clause_word" => "Article",
      "clause" => "{ clause_word }",
    }).label(tree)
    expect(result.labels_by_element_id["c1"].value).to eq("Article 1")
  end

  # The fleet's nesting limit (kaleidl/kaleidl#108): five chained catalog
  # references resolve and the sixth raises — the boundary the Rust core,
  # kaleidl-ts and kaleidl-py enforce with their empty-starting stacks.
  it "resolves five chained catalog references and refuses the sixth" do
    tree = el("document", "doc", [el("clause", "c1")], context: "DocumentContext")
    chain = (1..4).to_h { |i| ["m#{i}", "{ m#{i + 1} }"] }
    five = { "clause" => "{ m1 }" }.merge(chain).merge("m5" => "Article")
    result = Kaleidl::Runtime::Engine.new(profile, labels: five).label(tree)
    expect(result.labels_by_element_id["c1"].value).to eq("Article 1")

    six = five.merge("m5" => "{ m6 }", "m6" => "Article")
    expect {
      Kaleidl::Runtime::Engine.new(profile, labels: six).label(tree)
    }.to raise_error(Kaleidl::ResolutionError, /nesting too deep/)
  end
end
