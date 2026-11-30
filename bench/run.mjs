#!/usr/bin/env node
// kaleidl bench — TypeScript leg.
//
// Run from the kaleidl-ts checkout so `./src` resolves (same layout
// rule as the rhoella bench):
//
//   cd ../kaleidl-ts && node --experimental-strip-types --import tsx \
//     ../kaleidl/bench/run.mjs \
//     <profile.yaml> <profile.lml> <tree.json> <iterations> <warmup> \
//     [sink.json]
//
// Prints one METRICS {...} JSON line; writes the sorted label map
// ({id: [local, global], ...}, compact, sorted keys) to sink.json.
// The internal YAML-vs-LML parity check must hold or the leg fails.

import * as fs from "node:fs";
import * as path from "node:path";
import { performance } from "node:perf_hooks";
import { pathToFileURL } from "node:url";

const t0 = performance.now();

// The kaleidl-ts checkout (standard org clone layout: the four repos
// side by side, so ../.. from this bench directory is the org root);
// override with KALEIDL_TS.
const tsRoot = process.env.KALEIDL_TS ??
  path.resolve(import.meta.dirname, "../../kaleidl-ts");
const { Engine, loadProfile } = await import(
  pathToFileURL(path.join(tsRoot, "src/index.ts")).href
);
const { loadProfileFile, loadLml } = await import(
  pathToFileURL(path.join(tsRoot, "src/node.ts")).href
);

const tImport = performance.now();

const [profileYamlPath, profileLmlPath, treePath] = process.argv.slice(2);
const iterations = Number(process.argv[5] ?? 100);
const warmup = Number(process.argv[6] ?? 10);
const sinkPath = process.argv[7] ?? null;
// process.argv is [node, script, yaml, lml, tree, iterations, warmup, sink]

function bestOf(reps, fn) {
  let best = Infinity;
  for (let i = 0; i < reps; i++) {
    const t = performance.now();
    fn();
    const elapsed = performance.now() - t;
    if (elapsed < best) best = elapsed;
  }
  return best;
}

async function bestOfAsync(reps, fn) {
  let best = Infinity;
  for (let i = 0; i < reps; i++) {
    const t = performance.now();
    await fn();
    const elapsed = performance.now() - t;
    if (elapsed < best) best = elapsed;
  }
  return best;
}

const raw = JSON.parse(fs.readFileSync(treePath, "utf8")).root;
function count(node) {
  let total = 0;
  const stack = [node];
  while (stack.length) {
    const n = stack.pop();
    total += 1;
    for (const child of n.children ?? []) stack.push(child);
  }
  return total;
}
const nodeCount = count(raw);

// -- profile load ------------------------------------------------------
const reps = 5;
const yamlText = fs.readFileSync(profileYamlPath, "utf8");
const lmlText = fs.readFileSync(profileLmlPath, "utf8");
const profileYaml = loadProfile(yamlText);
const tYaml = bestOf(reps, () => loadProfile(yamlText));
const profileLml = await loadLml(lmlText);
const tLml = await bestOfAsync(reps, () => loadLml(lmlText));

const tProfile = performance.now();

function sinkOf(engine) {
  const out = {};
  for (const [id, label] of [...engine.labels.entries()].sort((a, b) =>
    a[0] < b[0] ? -1 : 1,
  )) {
    out[id] = [label.value, label.reference];
  }
  return JSON.stringify(out);
}

// -- startup: first label ---------------------------------------------
const engine = new Engine(profileYaml);
const first = engine.label(raw);
const tFirstLabel = performance.now();

const sinkYaml = sinkOf(engine);

// -- labeling throughput ----------------------------------------------
for (let i = 0; i < warmup; i++) engine.label(raw);
const best = bestOf(3, () => {
  for (let i = 0; i < iterations; i++) engine.label(raw);
});
const labelMs = (best / iterations);

// -- YAML vs LML realization parity -----------------------------------
const sinkLml = sinkOf(new Engine(profileLml).label(raw));
if (sinkYaml !== sinkLml) {
  throw new Error("YAML and LML realizations disagree");
}

if (sinkPath) fs.writeFileSync(sinkPath, sinkYaml);

console.log(JSON.stringify({
  engine: "kaleidl-ts",
  node_count: nodeCount,
  labeled: engine.labels.size,
  profile_yaml_ms: Math.round(tYaml * 1000) / 1000,
  profile_lml_ms: Math.round(tLml * 1000) / 1000,
  label_ms: Math.round(labelMs * 10000) / 10000,
  labels_per_sec: Math.round(engine.labels.size / (labelMs / 1000)),
  iterations,
  startup_ms: {
    t_script_to_import: Math.round((tImport - t0) * 10) / 10,
    t_profile_load: Math.round((tProfile - tImport) * 10) / 10,
    t_first_label: Math.round((tFirstLabel - tProfile) * 10) / 10,
  },
  lml_parity: true,
}));

// loadProfileFile is exercised so the file-loader path stays honest too.
loadProfileFile(profileYamlPath);
