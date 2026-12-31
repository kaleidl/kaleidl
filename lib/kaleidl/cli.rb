# frozen_string_literal: true

require "optparse"
require "json"

module Kaleidl
  # The `kaleidl` command line: label a document tree, verify the labels
  # a document carries, compile profiles to the cache form, print a
  # profile's canonical LML, validate profiles, lint profiles and
  # documents, diff two profiles, report error-tolerant labeling, list
  # and initialize convention and flavor profiles, print the versions.
  module CLI
    USAGE = <<~USAGE
      usage: kaleidl <command> [options] [args]

      commands:
        label [--catalog FILE] [--format json|text|manifest|jsonld] [--compiled] PROFILE DOCUMENT
            label the document tree with the profile; prints the labels
            keyed by element id (assignment and reference); manifest adds
            each label's provenance: hierarchical path, sequence_value,
            position, labeller_id and anchor; jsonld prints the JSON-LD
            label manifest (kaleidl-label-manifest-jsonld/1); --compiled
            reads a compiled profile
        label-report [--catalog FILE] [--compiled] [--format json|text] PROFILE DOCUMENT
            error-tolerant labeling: every element that renders keeps its
            label, every element that fails is omitted and recorded under
            "errors"; prints the report {labels, anchors, errors} as pretty
            JSON with --format json (default, the testsuite label-report
            vectors' shape), or with --format text one
            <id><TAB><assignment><TAB><reference><TAB><anchor> line per
            labeled element (anchor empty when absent) followed by one
            error<TAB><element><TAB><code><TAB><message> line per error;
            exits 0 even when errors is non-empty
        verify [--labels FILE] [--catalog FILE] [--format text|json] [--compiled] PROFILE DOCUMENT
            re-label the document and check the labels the document
            carries — each element's "label" (or "kaleidl-assignment" /
            "kaleidl-reference") field, or a {id: label} map given with
            --labels — against the profile; every element whose label
            differs is reported with its expected label and provenance,
            and the command exits 1 on any drift
        compile PROFILE [OUT]
            compile the profile to the cache form (JSON) — loads without
            the grammar; printed to stdout, or written to OUT
        to-lml PROFILE
            print the canonical LML realization of a profile
        validate PROFILE...
            load each profile; the first failure exits 1
        lint [--format text|json|sarif] [--sarif] PROFILE...
            the profile lint: instances no path from the style reaches,
            contexts no labeller labels in, labellers without a template,
            duplicate labeller ids, sequences shadowing a built-in; one
            finding per line (path, severity, code, instance, message)
            with --format text, a {path: [findings]} JSON object with
            --format json, or SARIF 2.1.0 JSON with --format sarif (or
            --sarif, Precono.to_sarif); exits 1 on any "error" finding
        diff [--format text|json] OLD_PROFILE NEW_PROFILE DOCUMENT
            label the document under both profiles and report every
            element id whose assignment, reference, hierarchical label
            or anchor differs; --format json prints {"changes": [...]}
            with element, field, old and new (null on a side that labels
            no such element); elements follow the new profile's document
            order, old-profile-only ids after them
        lint-document [--format text|json|sarif] DOCUMENT
            lint the content tree without a profile: missing and
            duplicate element ids, self and dangling targets; one finding
            per line (code, severity, element, message) with --format
            text, an array of findings with --format json, or SARIF 2.1.0
            JSON with --format sarif (Precono.to_sarif)
        profile list [--conventions|--flavors] [--json]
            list a profile catalogue: the convention profile library by
            default (--conventions), or the Metanorma flavor profiles
            (--flavors); one <id><TAB><title><TAB><description> line per
            profile in catalogue order, or a JSON array of {id, title,
            description} entries with --json
        init CONVENTION [--format lml|yaml] [--out FILE]
        init --flavor ID [--format lml|yaml] [--out FILE]
            write a convention or flavor profile's source to stdout (or
            to FILE with --out): the LML source by default, or its YAML
            realization with --format yaml; an unknown CONVENTION or
            flavor exits 2 naming the valid ids
        version
            the gem version and the engine (core) version

      A profile path ending in .yaml or .yml parses as YAML, anything else
      as LML. A document is JSON in the testsuite vectors' shape: a "root"
      element (or the bare element) carrying id, type, context,
      definition, number and children.
    USAGE

    # A CLI-level error carrying its exit status.
    class Failure < StandardError
      attr_reader :status

      def initialize(message, status = 1)
        super(message)
        @status = status
      end
    end

    module_function

    # Runs the command line and returns the process exit status.
    def run(argv)
      command, *rest = argv
      case command
      when "label" then label(rest)
      when "label-report" then label_report(rest)
      when "verify" then verify(rest)
      when "compile" then compile(rest)
      when "to-lml" then to_lml(rest)
      when "validate" then validate(rest)
      when "lint" then lint(rest)
      when "diff" then diff(rest)
      when "lint-document" then lint_document(rest)
      when "profile" then profile(rest)
      when "init" then init(rest)
      when "version", "--version", "-v" then version
      when "help", "--help", "-h" then $stdout.puts(USAGE) || 0
      when nil then raise Failure.new("no command given (see `kaleidl help`)", 2)
      else raise Failure.new("unknown command #{command.inspect} (see `kaleidl help`)", 2)
      end
    rescue Failure => e
      emit_error(e.message)
      e.status
    rescue Kaleidl::Error, OptionParser::ParseError, JSON::ParserError, Errno::ENOENT => e
      emit_error(e.message)
      1
    end

    # Writes a CLI error line to stderr ("kaleidl: <message>").
    def emit_error(message)
      $stderr.puts("kaleidl: #{message}")
    end

    # Builds the engine's labeling result for a profile and document
    # root.
    def label_result(profile, catalog, root)
      Kaleidl::Runtime::Engine.new(profile, labels: catalog)
        .label(build_element(root))
    end

    def label(argv)
      catalog_path = nil
      format = "json"
      compiled = false
      OptionParser.new do |opts|
        opts.banner = "usage: kaleidl label [--catalog FILE] [--format json|text|manifest|jsonld] [--compiled] PROFILE DOCUMENT"
        opts.on("--catalog FILE", "host label catalog: JSON message id -> Fluent pattern") { |v| catalog_path = v }
        opts.on("--format FORMAT", %w[json text manifest jsonld], "json (default), text, manifest or jsonld") { |v| format = v }
        opts.on("--compiled", "PROFILE is a compiled profile (kaleidl compile), not LML or YAML") { compiled = true }
      end.parse!(argv)
      profile_path, document_path = argv
      unless profile_path && document_path
        raise Failure.new("usage: kaleidl label [--catalog FILE] [--format json|text|manifest|jsonld] [--compiled] PROFILE DOCUMENT", 2)
      end

      profile = load_profile_arg(profile_path, compiled: compiled)
      document = JSON.parse(File.read(document_path))
      root = document.is_a?(Hash) && document.key?("root") ? document["root"] : document
      catalog = catalog_path ? JSON.parse(File.read(catalog_path)) : {}
      result = label_result(profile, catalog, root)
      labels = result.labels_by_element_id

      case format
      when "text"
        labels.each { |id, label| $stdout.puts "#{id}\t#{label.value}\t#{label.reference}" }
      when "manifest"
        $stdout.puts JSON.generate(result.manifest)
      when "jsonld"
        $stdout.print(result.manifest_jsonld_json)
      else
        out = labels.to_h do |id, label|
          [id, { "assignment" => label.value, "reference" => label.reference }]
        end
        $stdout.puts JSON.generate(out)
      end
      0
    end

    # `kaleidl label-report`: error-tolerant labeling — the conformance
    # report {labels, anchors, errors} of `Runtime::Engine#label_report`,
    # as pretty JSON (default, the testsuite vectors' shape) or one line
    # per labeled element then one line per error with `--format text`.
    # Exits 0 even when errors is non-empty: the report is the result.
    def label_report(argv)
      usage = "usage: kaleidl label-report [--catalog FILE] [--compiled] [--format json|text] PROFILE DOCUMENT"
      catalog_path = nil
      format = "json"
      compiled = false
      begin
        OptionParser.new do |opts|
          opts.banner = usage
          opts.on("--catalog FILE", "host label catalog: JSON message id -> Fluent pattern") { |v| catalog_path = v }
          opts.on("--format FORMAT", %w[json text], "json (default) or text") { |v| format = v }
          opts.on("--compiled", "PROFILE is a compiled profile (kaleidl compile), not LML or YAML") { compiled = true }
        end.parse!(argv)
      rescue OptionParser::ParseError => e
        raise Failure.new("#{usage} (#{e.message})", 2)
      end
      profile_path, document_path = argv
      raise Failure.new(usage, 2) unless profile_path && document_path && argv.length == 2

      profile = load_profile_arg(profile_path, compiled: compiled)
      document = JSON.parse(File.read(document_path))
      root = document.is_a?(Hash) && document.key?("root") ? document["root"] : document
      catalog = catalog_path ? JSON.parse(File.read(catalog_path)) : {}
      report = Kaleidl::Runtime::Engine.new(profile, labels: catalog)
      report = report.label_report(build_element(root))

      if format == "text"
        report.result.labels_by_element_id.each do |id, label|
          $stdout.puts [id, label.value, label.reference,
                        report.result.anchors_by_element_id[id]].join("\t")
        end
        report.errors.each do |error|
          $stdout.puts ["error", error.element, error.code, error.message].join("\t")
        end
      else
        $stdout.puts JSON.pretty_generate(label_report_hash(report))
      end
      0
    end

    # The conformance shape of a {Runtime::LabelReport} (the testsuite's
    # vectors/expected/label-report.json): labels and anchors keyed by
    # element id in document order, errors in document/plan order.
    def label_report_hash(report)
      {
        "labels" => report.result.labels_by_element_id.transform_values do |label|
          { "assignment" => label.value, "reference" => label.reference }
        end,
        "anchors" => report.result.anchors_by_element_id,
        "errors" => report.errors.map(&:to_hash),
      }
    end

    # `kaleidl verify`: re-label the document tree and compare the labels
    # the document carries — inline element fields or a {id: label} map —
    # with what the profile produces; every differing element is reported.
    def verify(argv)
      catalog_path = nil
      labels_path = nil
      format = "text"
      compiled = false
      OptionParser.new do |opts|
        opts.banner = "usage: kaleidl verify [--labels FILE] [--catalog FILE] [--format text|json] [--compiled] PROFILE DOCUMENT"
        opts.on("--labels FILE", "labels map JSON: element id -> label string or {assignment, reference}") { |v| labels_path = v }
        opts.on("--catalog FILE", "host label catalog: JSON message id -> Fluent pattern") { |v| catalog_path = v }
        opts.on("--format FORMAT", %w[text json], "text (default) or json") { |v| format = v }
        opts.on("--compiled", "PROFILE is a compiled profile (kaleidl compile), not LML or YAML") { compiled = true }
      end.parse!(argv)
      profile_path, document_path = argv
      unless profile_path && document_path
        raise Failure.new("usage: kaleidl verify [--labels FILE] [--catalog FILE] [--format text|json] [--compiled] PROFILE DOCUMENT", 2)
      end

      profile = load_profile_arg(profile_path, compiled: compiled)
      document = JSON.parse(File.read(document_path))
      root = document.is_a?(Hash) && document.key?("root") ? document["root"] : document
      catalog = catalog_path ? JSON.parse(File.read(catalog_path)) : {}
      expected = label_result(profile, catalog, root).labels_by_element_id
      found = labels_path ? found_from_map(JSON.parse(File.read(labels_path))) : found_in_tree(root)
      if found.empty?
        raise Failure.new("no labels found in #{document_path} (put label fields on the elements or pass --labels FILE)")
      end

      drift = verify_drift(root, found, expected)
      if format == "json"
        $stdout.puts JSON.generate({ "ok" => drift.empty?, "checked" => found.size, "drift" => drift })
      elsif drift.empty?
        $stdout.puts "ok\t#{found.size} labels"
      else
        drift.each { |entry| $stdout.puts verify_line(entry) }
        $stdout.puts "drift\t#{drift.size} of #{found.size} labels"
      end
      drift.empty? ? 0 : 1
    end

    # The labels a tree carries on its elements: any element's "label"
    # (a string, or an {assignment, reference} object) or its
    # "kaleidl-assignment" / "kaleidl-reference" fields, keyed by id.
    def found_in_tree(node, found = {})
      return found unless node.is_a?(Hash)

      id = node["id"]
      record = found_record(node["label"])
      if record.nil? && (node.key?("kaleidl-assignment") || node.key?("kaleidl-reference"))
        record = found_record("assignment" => node["kaleidl-assignment"], "reference" => node["kaleidl-reference"])
      end
      found[id] = record if record && id.is_a?(String) && !id.empty?
      (node["children"] || []).each { |child| found_in_tree(child, found) }
      found
    end

    # A {id => label} map from --labels, each label a string or an
    # {assignment, reference} object.
    def found_from_map(map)
      map.to_h { |id, value| [id, found_record(value) || {}] }
    end

    # One carried label normalized to {"assignment" =>, "reference" =>}.
    def found_record(value)
      case value
      when String
        { "assignment" => value }
      when Hash
        record = {}
        record["assignment"] = value["assignment"] if value.key?("assignment")
        record["reference"] = value["reference"] if value.key?("reference")
        record.empty? ? nil : record
      end
    end

    # Every element whose carried label differs from what the profile
    # produces: changed (assignment or carried reference differs), missing
    # (the profile labels the element, the document carries no label) or
    # unexpected (the document carries a label the profile does not give).
    def verify_drift(root, found, expected)
      drift = []
      seen = {}
      walk_ids(root) do |id|
        next if seen[id]

        seen[id] = true
        compare_label(id, found[id], expected[id], found.key?(id), drift)
      end
      found.each_key do |id|
        drift << verify_entry("unexpected", id, found[id], nil) unless seen[id]
      end
      drift
    end

    def compare_label(id, found_label, expected_label, carried, drift)
      if expected_label.nil?
        drift << verify_entry("unexpected", id, found_label, nil) if carried
      elsif !carried
        drift << verify_entry("missing", id, nil, expected_label)
      elsif found_label["assignment"] != expected_label.value ||
            (found_label.key?("reference") && found_label["reference"] != expected_label.reference)
        drift << verify_entry("changed", id, found_label, expected_label)
      end
    end

    def verify_entry(kind, id, found_label, expected_label)
      entry = { "id" => id, "kind" => kind, "found" => found_label }
      if expected_label
        entry["expected"] = { "assignment" => expected_label.value, "reference" => expected_label.reference }
        provenance = manifest_entry(expected_label).slice(
          "hierarchical", "sequence_value", "position", "labeller_id"
        )
        provenance["anchor"] = expected_label.anchor unless expected_label.anchor.nil?
        entry["provenance"] = provenance
      else
        entry["expected"] = nil
        entry["provenance"] = nil
      end
      entry
    end

    def verify_line(entry)
      provenance = entry["provenance"] || {}
      found = entry["found"] || {}
      expected_label = entry["expected"] || {}
      cells = [
        entry["kind"], entry["id"],
        "found=#{found['assignment']}", "expected=#{expected_label['assignment']}",
        "found_reference=#{found['reference']}", "expected_reference=#{expected_label['reference']}",
        "labeller=#{provenance['labeller_id']}", "hierarchical=#{provenance['hierarchical']}",
        "sequence_value=#{provenance['sequence_value']}", "position=#{provenance['position']}"
      ]
      cells << "anchor=#{provenance['anchor']}" if provenance.key?("anchor")
      cells.join("\t")
    end

    # The full provenance record of one label, the same shape the core's
    # `manifest` bin prints (kaleidl/kaleidl-rs#85, anchor since #136).
    def manifest_entry(label)
      {
        "assignment" => label.value, "reference" => label.reference,
        "hierarchical" => label.hierarchical, "sequence_value" => label.sequence_value,
        "position" => label.position, "labeller_id" => label.labeller_id,
        "anchor" => label.anchor
      }
    end

    # The profile behind a path: the compiled form with --compiled, the
    # YAML or LML realization otherwise.
    def load_profile_arg(path, compiled: false)
      compiled ? Kaleidl.load_profile_compiled(File.read(path)) : Kaleidl.load_profile(path)
    end

    def compile(argv)
      profile_path, out_path = argv
      raise Failure.new("usage: kaleidl compile PROFILE [OUT]", 2) unless profile_path

      text = Kaleidl.load_profile(profile_path).to_compiled
      if out_path
        File.write(out_path, text)
        $stdout.puts "#{out_path}\t#{text.bytesize} bytes\t#{Kaleidl::COMPILED_PROFILE_SCHEMA}"
      else
        $stdout.print(text.end_with?("\n") ? text : "#{text}\n")
      end
      0
    end

    # Yields the non-empty element ids of a document tree in document
    # order (the manifest's key order, as in the core's manifest bin).
    def walk_ids(node, &block)
      unless node.is_a?(Hash)
        return
      end

      yield node["id"] if node["id"].is_a?(String) && !node["id"].empty?
      (node["children"] || []).each { |child| walk_ids(child, &block) }
    end

    def build_element(node)
      unless node.is_a?(Hash) && node["type"]
        raise Failure.new("a document element is a JSON object with a type")
      end

      element = Kaleidl::ContentElement.new(
        id: node["id"], type: node["type"], label_context: node["context"],
        definition: node["definition"], number: node["number"],
        target: node["target"]
      )
      (node["children"] || []).each { |child| element.add_child(build_element(child)) }
      element
    end

    def to_lml(argv)
      profile_path = argv.first
      raise Failure.new("usage: kaleidl to-lml PROFILE", 2) unless profile_path

      lml = Kaleidl.load_profile(profile_path).to_lml
      $stdout.print(lml.end_with?("\n") ? lml : "#{lml}\n")
      0
    end

    def validate(argv)
      raise Failure.new("usage: kaleidl validate PROFILE...", 2) if argv.empty?

      status = 0
      argv.each do |path|
        profile = Kaleidl.load_profile(path)
        $stdout.puts "ok\t#{path}\t#{profile.instances.size} instances"
      rescue Kaleidl::Error => e
        emit_error("#{path}: #{e.message}")
        status = 1
      end
      status
    end

    # `kaleidl lint`: the profile lint — every finding per profile; exit
    # 1 when any finding is an error. `--sarif` / `--format sarif` emits
    # the findings as Precono.to_sarif SARIF 2.1.0 JSON.
    def lint(argv)
      format = "text"
      OptionParser.new do |opts|
        opts.banner = "usage: kaleidl lint [--format text|json|sarif] [--sarif] PROFILE..."
        opts.on("--format FORMAT", %w[text json sarif], "text (default), json or sarif") { |v| format = v }
        opts.on("--sarif", "print SARIF 2.1.0 JSON (Precono.to_sarif)") { format = "sarif" }
      end.parse!(argv)
      raise Failure.new("usage: kaleidl lint [--format text|json|sarif] [--sarif] PROFILE...", 2) if argv.empty?

      profiles = argv.to_h { |path| [path, Kaleidl.load_profile(path)] }
      findings = profiles.transform_values { |profile| Kaleidl.lint(profile) }
      if format == "sarif"
        diagnostics = profiles.values.flat_map { |profile| Kaleidl.lint_diagnostics(profile) }
        $stdout.puts JSON.generate(Precono.to_sarif(diagnostics))
      elsif format == "json"
        $stdout.puts JSON.generate(findings)
      else
        findings.each do |path, list|
          if list.empty?
            $stdout.puts "#{path}\tok\t0 findings"
          else
            list.each do |finding|
              $stdout.puts "#{path}\t#{finding['severity']}\t#{finding['code']}\t#{finding['instance']}\t#{finding['message']}"
            end
          end
        end
      end
      findings.values.flatten.any? { |finding| finding["severity"] == "error" } ? 1 : 0
    end

    # `kaleidl diff`: label the document under two profiles and report
    # every differing field (assignment, reference, hierarchical,
    # anchor) per element id (kaleidl/kaleidl-rs#136). Elements follow
    # the new profile's document order; ids only the old profile labels
    # follow, in the old profile's document order.
    def diff(argv)
      format = "text"
      OptionParser.new do |opts|
        opts.banner = "usage: kaleidl diff [--format text|json] OLD_PROFILE NEW_PROFILE DOCUMENT"
        opts.on("--format FORMAT", %w[text json], "text (default) or json") { |v| format = v }
      end.parse!(argv)
      old_path, new_path, document_path = argv
      unless old_path && new_path && document_path
        raise Failure.new("usage: kaleidl diff [--format text|json] OLD_PROFILE NEW_PROFILE DOCUMENT", 2)
      end

      document = JSON.parse(File.read(document_path))
      root = document.is_a?(Hash) && document.key?("root") ? document["root"] : document
      old_result = label_result(load_profile_arg(old_path), {}, root)
      new_result = label_result(load_profile_arg(new_path), {}, root)
      changes = diff_changes(root, old_result, new_result)

      if format == "json"
        $stdout.puts JSON.generate({ "changes" => changes })
      else
        changes.each do |change|
          $stdout.puts [change["element"], change["field"], change["old"] || "", change["new"] || ""].join("\t")
        end
      end
      0
    end

    # Every differing field of every element id, in the order assignment,
    # reference, hierarchical, anchor; a side that labels no such element
    # (or has no anchor) contributes nil.
    def diff_changes(root, old_result, new_result)
      old_labels = old_result.labels_by_element_id
      new_labels = new_result.labels_by_element_id
      old_anchors = old_result.anchors_by_element_id
      new_anchors = new_result.anchors_by_element_id
      ids = plan_order_ids(root, new_labels, nil) +
            plan_order_ids(root, old_labels, new_labels)
      ids.each_with_object([]) do |id, changes|
        old_label = old_labels[id]
        new_label = new_labels[id]
        [
          ["assignment", old_label&.value, new_label&.value],
          ["reference", old_label&.reference, new_label&.reference],
          ["hierarchical", old_label&.hierarchical, new_label&.hierarchical],
          ["anchor", old_anchors[id], new_anchors[id]]
        ].each do |field, old_value, new_value|
          next if old_value == new_value

          changes << {
            "element" => id, "field" => field,
            "old" => old_value, "new" => new_value
          }
        end
      end
    end

    # The element ids labeled by +labels+ in the document's plan
    # (pre-order) order, a repeated id keeping its first position; ids
    # present in +exclude+ are skipped.
    def plan_order_ids(root, labels, exclude)
      seen = {}
      ids = []
      walk_ids(root) do |id|
        next if seen[id] || !labels.key?(id) || exclude&.key?(id)

        seen[id] = true
        ids << id
      end
      ids
    end

    # `kaleidl lint-document`: the document lint over a content tree,
    # without a profile (kaleidl/kaleidl-rs#136).
    def lint_document(argv)
      format = "text"
      OptionParser.new do |opts|
        opts.banner = "usage: kaleidl lint-document [--format text|json|sarif] DOCUMENT"
        opts.on("--format FORMAT", %w[text json sarif], "text (default), json or sarif") { |v| format = v }
      end.parse!(argv)
      document_path = argv.first
      raise Failure.new("usage: kaleidl lint-document [--format text|json|sarif] DOCUMENT", 2) unless document_path

      document = JSON.parse(File.read(document_path))
      root = document.is_a?(Hash) && document.key?("root") ? document["root"] : document
      findings = Kaleidl.lint_document(build_element(root))
      case format
      when "json"
        $stdout.puts JSON.generate(findings.map { |finding| finding_entry(finding) })
      when "sarif"
        diagnostics = Kaleidl.document_lint_diagnostics(findings)
        $stdout.puts JSON.generate(Precono.to_sarif(diagnostics))
      else
        findings.each do |finding|
          $stdout.puts [
            finding.code, finding.severity,
            finding.element || "", finding.message
          ].join("\t")
        end
      end
      0
    end

    # One document-lint finding as the core's `{code, severity, element,
    # message}` record (`element` null when absent).
    def finding_entry(finding)
      {
        "code" => finding.code, "severity" => finding.severity,
        "element" => finding.element, "message" => finding.message
      }
    end

    # `kaleidl profile`: the profile catalogues (conventions and flavors).
    def profile(argv)
      subcommand, *rest = argv
      case subcommand
      when "list" then profile_list(rest)
      when nil then raise Failure.new("usage: kaleidl profile list [--conventions|--flavors] [--json]", 2)
      else raise Failure.new("unknown profile command #{subcommand.inspect} (see `kaleidl help`)", 2)
      end
    end

    # `kaleidl profile list`: a catalogue in catalogue order — the
    # convention profile library by default (or with `--conventions`),
    # the Metanorma flavor profiles with `--flavors` — one
    # `<id><TAB><title><TAB><description>` line each (whitespace runs in
    # the flavor definitions collapsed to single spaces), or a JSON array
    # of `{id, title, description}` entries with `--json`.
    def profile_list(argv)
      usage = "usage: kaleidl profile list [--conventions|--flavors] [--json]"
      json = false
      conventions = false
      flavors = false
      begin
        OptionParser.new do |opts|
          opts.banner = usage
          opts.on("--conventions", "list the convention profile library (default)") { conventions = true }
          opts.on("--flavors", "list the Metanorma flavor profiles") { flavors = true }
          opts.on("--json", "print a JSON array of {id, title, description}") { json = true }
        end.parse!(argv)
      rescue OptionParser::ParseError => e
        raise Failure.new("#{usage} (#{e.message})", 2)
      end
      raise Failure.new(usage, 2) unless argv.empty?
      raise Failure.new("--conventions and --flavors are mutually exclusive", 2) if conventions && flavors

      entries = flavors ? Kaleidl::Flavors.all : Kaleidl::Conventions.all
      if json
        records = entries.map do |entry|
          { "id" => entry.id, "title" => entry.title, "description" => entry.description }
        end
        $stdout.puts JSON.generate(records)
      else
        entries.each do |entry|
          $stdout.puts "#{entry.id}\t#{catalogue_field(entry.title)}\t#{catalogue_field(entry.description)}"
        end
      end
      0
    end

    # One catalogue field rendered for a text listing: whitespace runs
    # (the flavor definitions are multi-line) collapsed to single spaces,
    # so every entry stays on one tab-separated line.
    def catalogue_field(text)
      text.split.join(" ")
    end

    # `kaleidl init CONVENTION` / `kaleidl init --flavor ID`: write the
    # convention's or flavor's profile source — the LML realization by
    # default, or the YAML realization with `--format yaml` — to stdout,
    # or to FILE with `--out`.
    def init(argv)
      usage = [
        "usage: kaleidl init CONVENTION [--format lml|yaml] [--out FILE]",
        "       kaleidl init --flavor ID [--format lml|yaml] [--out FILE]",
      ].join("\n")
      format = "lml"
      out_path = nil
      flavor_id = nil
      begin
        OptionParser.new do |opts|
          opts.banner = usage
          opts.on("--flavor ID", "write the Metanorma flavor profile ID") { |v| flavor_id = v }
          opts.on("--format FORMAT", %w[lml yaml], "lml (default) or yaml") { |v| format = v }
          opts.on("--out FILE", "write to FILE instead of stdout") { |v| out_path = v }
        end.parse!(argv)
      rescue OptionParser::ParseError => e
        raise Failure.new("#{usage} (#{e.message})", 2)
      end
      convention_id = argv.shift

      if flavor_id
        raise Failure.new("init takes either a convention argument or --flavor, not both", 2) if convention_id
        raise Failure.new(usage, 2) unless argv.empty?

        flavor = Kaleidl::Flavors.find(flavor_id)
        unless flavor
          raise Failure.new(
            "unknown flavor #{flavor_id.inspect} (valid: #{Kaleidl::Flavors.ids.join(', ')})", 2
          )
        end
        source = format == "yaml" ? flavor.yaml : flavor.lml
      else
        raise Failure.new(usage, 2) if convention_id.nil? || !argv.empty?

        convention = Kaleidl::Conventions.find(convention_id)
        unless convention
          raise Failure.new(
            "unknown convention #{convention_id.inspect} (valid: #{Kaleidl::Conventions.ids.join(', ')})", 2
          )
        end
        source = format == "yaml" ? convention.yaml : convention.lml
      end

      out_path ? File.write(out_path, source) : $stdout.print(source)
      0
    end

    def version
      $stdout.puts "kaleidl #{Kaleidl::VERSION} (engine #{Kaleidl.version})"
      0
    end
  end
end
