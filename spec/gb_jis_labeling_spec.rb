# frozen_string_literal: true

require "spec_helper"

# The GB and JIS document labeling through the LADL engine (kaleidl#34):
# the gb-2020 and jis-2019 DocumentStyle profiles (metanorma/
# standoc-models @ eb307b2, document-style/) as MN 112 labeling profile
# instances, driving byte-exact label emission over flavor-shaped
# document trees — including GB/T 1.1—2020's restart scopes (9.10.2
# examples and 9.11.2 notes restart per enclosing clause; 9.12.1
# footnotes continuous from the foreword).
RSpec.describe "GB 2020 and JIS 2019 DocumentStyle labeling" do
  def el(type, id, children = [], context: nil)
    Kaleidl::ContentElement.new(id: id, type: type, label_context: context,
                                children: children)
  end

  def profile_for(base)
    Kaleidl.load_profile(File.expand_path("fixtures/#{base}_label_style.lml", __dir__))
  end

  describe "the JIS Z 8301:2019 walk" do
    # Two body clauses (each carrying a figure, a table, a formula, a
    # note and a footnote) and one annex with a clause and a figure.
    let(:tree) do
      el("document", "doc", [
           el("clause", "c1", [
                el("figure", "f1"),
                el("table", "t1"),
                el("formula", "fm1"),
                el("note", "n1"),
                el("footnote", "fn1"),
              ], context: "ClauseContext"),
           el("clause", "c2", [
                el("figure", "f2"),
                el("table", "t2"),
                el("formula", "fm2"),
                el("note", "n2"),
                el("footnote", "fn2"),
              ], context: "ClauseContext"),
           el("annex", "ax", [
                el("clause", "axc1", [], context: "AnnexClauseContext"),
                el("figure", "af1"),
              ], context: "AnnexContext"),
         ], context: "DocumentContext")
    end

    subject(:result) { Kaleidl::Runtime::Engine.new(profile_for("jis_2019")).label(tree) }

    let(:locals) { result.labels_by_element_id.transform_values(&:value) }
    let(:globals) { result.labels_by_element_id.transform_values(&:global_value) }

    it "emits the full label map byte-exactly" do
      expect(locals).to eq(
        "c1" => "1",
        "f1" => "図1",
        "t1" => "表1",
        "fm1" => "(1)",
        "n1" => "注記1",
        "fn1" => "1",
        "c2" => "2",
        "f2" => "図2",
        "t2" => "表2",
        "fm2" => "(2)",
        "n2" => "注記1",
        "fn2" => "2",
        "ax" => "附属書A",
        "axc1" => "A.1",
        "af1" => "図A.1",
      )
    end

    it "labels clauses in arabic" do
      expect(locals.values_at("c1", "c2")).to eq(%w[1 2])
    end

    it "runs 図 and 表 continuously across the body" do
      expect(locals.values_at("f1", "f2")).to eq(%w[図1 図2])
      expect(locals.values_at("t1", "t2")).to eq(%w[表1 表2])
    end

    it "designates formulas (1), (2)" do
      expect(locals.values_at("fm1", "fm2")).to eq(%w[(1) (2)])
    end

    it "restarts 注記 per clause" do
      expect(locals["n2"]).to eq("注記1")
    end

    it "renumbers the annex 附属書A with its clause and figure" do
      expect(locals.values_at("ax", "axc1", "af1")).to eq(%w[附属書A A.1 図A.1])
    end

    it "counts footnotes continuously across the document" do
      expect(locals.values_at("fn1", "fn2")).to eq(%w[1 2])
    end

    it "carries the jis-2019 xref forms as global labels" do
      expect(globals.values_at("c1", "ax", "af1", "f1")).to eq(%w[1 附属書A 図A.1 図1])
    end

    it "does not label the document root" do
      expect(result.local_for(tree)).to be_nil
    end
  end

  describe "the GB/T 1.1—2020 walk" do
    # The 9.10.2/9.11.2 case: clauses 1 and 2 with subclauses each
    # carrying notes and examples. The subclauses declare no context of
    # their own: their notes and examples inherit the enclosing clause's
    # association, so they continue across subclauses within one clause
    # and restart in the next — GB's per-clause restart, not per
    # subclause.
    let(:tree) do
      el("document", "doc", [
           el("foreword", "fw", [el("footnote", "fn1")]),
           el("clause", "c1", [
                el("subclause", "c1s1", [el("note", "n1"), el("example", "ex1")]),
                el("subclause", "c1s2", [el("note", "n2"), el("example", "ex2")]),
                # The figure and the table declare the contexts that scope
                # their footnotes (MN 112: the host declares where a labeling
                # scope begins); the context binds no figure/table labeller,
                # so the elements themselves still label through the document.
                el("figure", "f1", [
                     el("subfigure", "f1a"),
                     el("figure_footnote", "ffn1"),
                   ], context: "FigureContext"),
                el("formula", "form1"),
                el("footnote", "fn2"),
              ], context: "ClauseContext"),
           el("clause", "c2", [
                el("subclause", "c2s1", [el("note", "n3"), el("example", "ex3")]),
                el("subclause", "c2s2", [el("note", "n4"), el("example", "ex4")]),
                el("figure", "f2"),
                el("table", "t1", [el("table_footnote", "tfn1")],
                   context: "TableContext"),
                el("formula", "form2"),
                el("footnote", "fn3"),
              ], context: "ClauseContext"),
           el("annex", "ax", [
                el("clause", "axc1", [
                     el("subclause", "axc1s1"),
                     el("figure", "af1"),
                     el("table", "at1"),
                     el("formula", "afm1"),
                   ], context: "AnnexClauseContext"),
                el("footnote", "fn4"),
              ], context: "AnnexContext"),
         ], context: "DocumentContext")
    end

    subject(:result) { Kaleidl::Runtime::Engine.new(profile_for("gb_2020")).label(tree) }

    let(:locals) { result.labels_by_element_id.transform_values(&:value) }
    let(:globals) { result.labels_by_element_id.transform_values(&:global_value) }

    it "emits the full label map byte-exactly" do
      expect(locals).to eq(
        "fn1" => "1)",
        "c1" => "1",
        "c1s1" => "1.1",
        "n1" => "注1：",
        "ex1" => "示例1：",
        "c1s2" => "1.2",
        "n2" => "注2：",
        "ex2" => "示例2：",
        "f1" => "图1",
        "f1a" => "a)",
        "ffn1" => "a)",
        "form1" => "(1)",
        "fn2" => "2)",
        "c2" => "2",
        "c2s1" => "2.1",
        "n3" => "注1：",
        "ex3" => "示例1：",
        "c2s2" => "2.2",
        "n4" => "注2：",
        "ex4" => "示例2：",
        "f2" => "图2",
        "t1" => "表1",
        "tfn1" => "a)",
        "form2" => "(2)",
        "fn3" => "3)",
        "ax" => "附录A",
        "axc1" => "A.1",
        "axc1s1" => "A.1.1",
        "af1" => "图A.1",
        "at1" => "表A.1",
        "afm1" => "(A.1)",
        "fn4" => "4)",
      )
    end

    it "continues 示例 across subclauses within one clause and restarts in the next (9.10.2)" do
      expect(locals.values_at("ex1", "ex2", "ex3")).to eq(%w[示例1： 示例2： 示例1：])
    end

    it "continues 注 across subclauses within one clause and restarts in the next (9.11.2)" do
      expect(locals.values_at("n1", "n2", "n3")).to eq(%w[注1： 注2： 注1：])
    end

    it "runs 图 and 表 continuously across the body (9.7.2.1, 9.8.2.1)" do
      expect(locals.values_at("f1", "f2")).to eq(%w[图1 图2])
      expect(locals.values_at("t1")).to eq(%w[表1])
    end

    it "re-prefixes annex figures and tables with the annex letter" do
      expect(locals.values_at("af1", "at1")).to eq(%w[图A.1 表A.1])
    end

    it "restarts subfigures and figure/table footnotes per figure and table (9.7.6.2, 9.12.2)" do
      expect(locals["f1a"]).to eq("a)")
      expect(locals["ffn1"]).to eq("a)")
      expect(locals["tfn1"]).to eq("a)")
    end

    it "designates formulas (1), (2) and (A.1) (9.9.2)" do
      expect(locals.values_at("form1", "form2", "afm1")).to eq(%w[(1) (2) (A.1)])
    end

    it "counts footnotes continuously from the foreword (9.12.1)" do
      expect(locals.values_at("fn1", "fn2", "fn3", "fn4")).to eq(%w[1) 2) 3) 4)])
    end

    it "labels the annex 附录A with its clause hierarchy" do
      expect(locals.values_at("ax", "axc1", "axc1s1")).to eq(%w[附录A A.1 A.1.1])
    end

    it "leaves the foreword itself unlabeled" do
      expect(result.local_for(tree.each.find { |e| e.id == "fw" })).to be_nil
    end

    it "carries the gb-2020 xref forms as global labels" do
      expect(globals.values_at("c1", "c1s1", "ax", "af1", "form1", "afm1"))
        .to eq(%w[第1章 1.1 附录A 图A.1 公式(1) 公式(A.1)])
    end

    describe "terminological entries (8.7.3.1: 条目编号不是条编号)" do
      # The terms clause is clause 3; its entries take the clause's own
      # position in the hierarchy (3.1, 3.2), and entries nested in an
      # entry take that entry's path (3.1.1).
      let(:tree) do
        el("document", "doc", [
             el("clause", "c1", [], context: "ClauseContext"),
             el("clause", "c2", [], context: "ClauseContext"),
             el("clause", "terms", [
                  el("term_entry", "te1", [el("term_entry", "te1_1")]),
                  el("term_entry", "te2"),
                ], context: "ClauseContext"),
           ], context: "DocumentContext")
      end

      it "numbers entries along the clause hierarchy, restarting per clause" do
        expect(locals).to eq(
          "c1" => "1",
          "c2" => "2",
          "terms" => "3",
          "te1" => "3.1",
          "te1_1" => "3.1.1",
          "te2" => "3.2",
        )
      end
    end
  end

  describe "realization round-trip (MN 112 label style realizations)" do
    def instance_data(profile)
      data = { "style" => profile.style.to_hash }
      profile.labeller_names.sort.each do |name|
        data["labeller:#{name}"] = profile.labeller(name).to_hash
      end
      profile.context_names.sort.each do |name|
        data["context:#{name}"] = profile.context(name).to_hash
      end
      profile.template_names.sort.each do |name|
        data["template:#{name}"] = profile.template(name).to_hash
      end
      profile.sequence_names.sort.each do |name|
        data["sequence:#{name}"] = profile.sequence(name).to_hash
      end
      data
    end

    %w[jis_2019 gb_2020].each do |base|
      specify "#{base}: the YAML realization derives the same instance data as the LML" do
        lml = Kaleidl::ProfileLoader.load_file(
          File.expand_path("fixtures/#{base}_label_style.lml", __dir__),
        )
        yaml = Kaleidl::ProfileLoader.load_file(
          File.expand_path("fixtures/#{base}_label_style.yaml", __dir__),
        )
        expect(instance_data(yaml)).to eq(instance_data(lml))
        expect(instance_data(lml).keys.size).to be > 20
      end

      specify "#{base}: loads through Kaleidl.load_profile by extension" do
        lml = Kaleidl.load_profile(
          File.expand_path("fixtures/#{base}_label_style.lml", __dir__),
        )
        yaml = Kaleidl.load_profile(
          File.expand_path("fixtures/#{base}_label_style.yaml", __dir__),
        )
        expect(yaml.style.name).to eq(lml.style.name)
        expect(yaml.labeller_names).to eq(lml.labeller_names)
        expect(yaml.context_names).to eq(lml.context_names)
      end
    end
  end
end
