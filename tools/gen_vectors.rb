# frozen_string_literal: true

# Vector generator: runs the Ruby reference (this monorepo) over the
# vector documents of a kaleidl-testsuite checkout and rewrites the
# expected labels maps. Mirrors rhoella's tools/gen_vectors.rb: run it,
# then diff — the committed expected maps must always equal the
# regeneration output of the reference.
#
# Usage: bundle exec ruby tools/gen_vectors.rb [<testsuite-checkout>]
#
# The checkout defaults to ../kaleidl-testsuite. Only the expected maps
# are regenerated; the profiles (LML SSOT + YAML realizations) and
# documents are inputs owned by the testsuite snapshot and the sync
# flow (tools/sync_testsuite.sh).

require "json"
require "kaleidl"

checkout = ARGV[0] || File.expand_path("../kaleidl-testsuite", __dir__)
vectors = File.join(checkout, "vectors")
abort "no vectors directory under #{checkout}" unless File.directory?(vectors)

# [profile, document, expected, labels] — the nine vector runs.
VECTOR_SETS = [
  %w[iso_iec_label_style.yaml golden-tree.json golden-tree-labels.json],
  %w[iso_iec_label_style.yaml multi-annex-tree.json multi-annex-tree-labels.json],
  %w[iso_iec_label_style.yaml list-levels-tree.json list-levels-tree-labels.json],
  %w[iso_iec_label_style.yaml directives-rules-tree.json directives-rules-tree-labels.json],
  %w[vocab-label-style.yaml vocab-tree.json vocab-tree-labels.json],
  ["vocab-label-style.yaml", "vocab-tree.json", "vocab-tree-labels-fr.json", "labels-fr.json"],
  %w[mn112a-label-style.yaml mn112a-tree.json mn112a-tree-labels.json],
  ["mn112a-label-style.yaml", "mn112a-tree.json", "mn112a-tree-labels-fr.json", "labels-fr.json"],
  %w[mn112-sequences.yaml sequences-tree.json sequences-tree-labels.json],
].freeze

def build(node)
  Kaleidl::ContentElement.new(
    id: node["id"],
    type: node["type"],
    label_context: node["context"],
    children: (node["children"] || []).map { |child| build(child) },
  )
end

VECTOR_SETS.each do |profile_name, document_name, expected_name, labels_name|
  profile = Kaleidl.load_profile(File.join(vectors, "profiles", profile_name))
  root = build(JSON.parse(File.read(File.join(vectors, "documents", document_name)))["root"])
  labels = labels_name ? JSON.parse(File.read(File.join(vectors, "documents", labels_name))) : {}
  labeled = Kaleidl::Runtime::Engine.new(profile, labels: labels).label(root).labels_by_element_id
  out = labeled.transform_values do |label|
    { "assignment" => label.value, "reference" => label.global_value }
  end
  File.write(File.join(vectors, "expected", expected_name), JSON.pretty_generate(out))
  warn "regenerated #{expected_name}"
end
warn "expected maps regenerated under #{vectors}/expected — diff before committing"
