#!/usr/bin/env python3
"""kaleidl bench — Python leg.

Usage:
    KALEIDL_PY=<kaleidl-py checkout> python3 bench/run_py.py \
        <profile.yaml> <profile.lml> <tree.json> <iterations> <warmup> \
        [sink.json]

Prints one METRICS {...} JSON line; writes the sorted label map
({id: [local, global], ...}, compact, sorted keys) to sink.json.
The internal YAML-vs-LML parity check must hold or the leg fails.
"""

import json
import os
import sys
import time
from pathlib import Path

_t0 = time.perf_counter()

_kaleidl_py = os.environ.get("KALEIDL_PY")
if _kaleidl_py:
    sys.path.insert(0, str(Path(_kaleidl_py) / "src"))

from kaleidl import Element, Engine, load_lml, load_profile  # noqa: E402

_t_import = time.perf_counter()

profile_yaml_path, profile_lml_path, tree_path = (
    sys.argv[1], sys.argv[2], sys.argv[3])
iterations = int(sys.argv[4]) if len(sys.argv) > 4 else 100
warmup = int(sys.argv[5]) if len(sys.argv) > 5 else 10
sink_path = sys.argv[6] if len(sys.argv) > 6 else None


def build(raw):
    return Element(
        type=raw["type"], id=raw["id"], context=raw.get("context"),
        children=[build(c) for c in raw.get("children") or []],
    )


def count(node):
    total = 0
    stack = [node]
    while stack:
        n = stack.pop()
        total += 1
        stack.extend(n.children)
    return total


def best_of(reps, fn):
    best = float("inf")
    for _ in range(reps):
        t = time.perf_counter()
        fn()
        elapsed = time.perf_counter() - t
        best = min(best, elapsed)
    return best


tree = build(json.loads(Path(tree_path).read_text(encoding="utf-8"))["root"])
node_count = count(tree)

# -- profile load ------------------------------------------------------
reps = 5
profile_yaml = load_profile(profile_yaml_path)
t_yaml = best_of(reps, lambda: load_profile(profile_yaml_path))
profile_lml = load_lml(Path(profile_lml_path).read_text(encoding="utf-8"))
t_lml = best_of(
    reps, lambda: load_lml(Path(profile_lml_path).read_text(encoding="utf-8")))

_t_profile = time.perf_counter()


def sink_of(engine):
    return {
        element_id: [label.value, label.reference]
        for element_id, label in sorted(engine.labels.items())
    }


# -- startup: first label ---------------------------------------------
engine = Engine(profile_yaml)
first = engine.label(tree)
_t_first_label = time.perf_counter()

sink_yaml = json.dumps(
    sink_of(engine), sort_keys=True, separators=(",", ":"),
    ensure_ascii=False)

# -- labeling throughput ----------------------------------------------
for _ in range(warmup):
    engine.label(tree)


def group():
    for _ in range(iterations):
        engine.label(tree)


best = best_of(3, group)
label_ms = best / iterations * 1000

# -- YAML vs LML realization parity -----------------------------------
sink_lml = json.dumps(
    sink_of(Engine(profile_lml).label(tree)), sort_keys=True,
    separators=(",", ":"), ensure_ascii=False)
if sink_yaml != sink_lml:
    raise SystemExit("YAML and LML realizations disagree")

if sink_path:
    Path(sink_path).write_text(sink_yaml, encoding="utf-8")

print(json.dumps({
    "engine": "kaleidl-py",
    "node_count": node_count,
    "labeled": len(first.labels),
    "profile_yaml_ms": round(t_yaml * 1000, 3),
    "profile_lml_ms": round(t_lml * 1000, 3),
    "label_ms": round(label_ms, 4),
    "labels_per_sec": round(len(first.labels) / (label_ms / 1000)),
    "iterations": iterations,
    "startup_ms": {
        "t_script_to_import": round((_t_import - _t0) * 1000, 1),
        "t_profile_load": round((_t_profile - _t_import) * 1000, 1),
        "t_first_label": round((_t_first_label - _t_profile) * 1000, 1),
    },
    "lml_parity": True,
}))
