#!/usr/bin/env ruby
# frozen_string_literal: true

# kaleidl bench — Ruby leg (the reference runtime).
#
# Usage:
#   ruby -Ilib bench/run.rb <profile.yaml> <profile.lml> <tree.json> \
#     <iterations> <warmup> [sink.json]
#
# Prints one METRICS {...} JSON line; writes the sorted label map
# ({id: [local, global], ...}, compact, sorted keys) to sink.json.
# The internal YAML-vs-LML parity check must hold or the leg fails.

$stdout.sync = true

t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)

require "json"
require "kaleidl"

t_import = Process.clock_gettime(Process::CLOCK_MONOTONIC)

profile_yaml_path = ARGV[0]
profile_lml_path = ARGV[1]
tree_path = ARGV[2]
iterations = (ARGV[3] || 100).to_i
warmup = (ARGV[4] || 10).to_i
sink_path = ARGV[5]

def best_of(reps, n)
  best = Float::INFINITY
  reps.times do
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    n.times { yield }
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t
    best = elapsed if elapsed < best
  end
  best
end

build_tree = lambda do |raw|
  Kaleidl::ContentElement.new(
    id: raw["id"], type: raw["type"], label_context: raw["context"],
    children: (raw["children"] || []).map { |c| build_tree.call(c) },
  )
end

tree = build_tree.call(JSON.parse(File.read(tree_path))["root"])
node_count = tree.each.count

# -- profile load -----------------------------------------------------
reps = 5
profile_yaml = Kaleidl.load_profile(profile_yaml_path)
t_yaml = best_of(reps, 1) { Kaleidl.load_profile(profile_yaml_path) }
profile_lml = Kaleidl.load_profile(profile_lml_path)
t_lml = best_of(reps, 1) { Kaleidl.load_profile(profile_lml_path) }

t_profile = Process.clock_gettime(Process::CLOCK_MONOTONIC)

sink_of = lambda do |result|
  result.labels_by_element_id
    .sort_by { |id, _| id }
    .each_with_object({}) { |(id, label), h| h[id] = [label.value, label.global_value] }
end

# -- startup: first label ---------------------------------------------
engine = Kaleidl::Runtime::Engine.new(profile_yaml)
first = engine.label(tree)
t_first_label = Process.clock_gettime(Process::CLOCK_MONOTONIC)

sink_yaml = JSON.generate(sink_of.call(first))

# -- labeling throughput ----------------------------------------------
warmup.times { engine.label(tree) }
best = best_of(3, iterations) { engine.label(tree) }
label_ms = best / iterations * 1000

# -- YAML vs LML realization parity -----------------------------------
sink_lml = JSON.generate(sink_of.call(Kaleidl::Runtime::Engine.new(profile_lml).label(tree)))
raise "YAML and LML realizations disagree" unless sink_yaml == sink_lml

File.write(sink_path, sink_yaml) if sink_path

puts({
  engine: "kaleidl-ruby",
  node_count: node_count,
  labeled: first.size,
  profile_yaml_ms: (t_yaml * 1000).round(3),
  profile_lml_ms: (t_lml * 1000).round(3),
  label_ms: label_ms.round(4),
  labels_per_sec: (first.size / (label_ms / 1000)).round(0),
  iterations: iterations,
  startup_ms: {
    t_script_to_import: ((t_import - t0) * 1000).round(1),
    t_profile_load: ((t_profile - t_import) * 1000).round(1),
    t_first_label: ((t_first_label - t_profile) * 1000).round(1),
  },
  lml_parity: true,
}.to_json)
