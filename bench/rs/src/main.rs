//! kaleidl bench — Rust leg.
//!
//! Usage (from bench/rs):
//!
//!   cargo run --release -- <profile.lml> <tree.json> \
//!     <iterations> <warmup> [sink.json]
//!
//! kaleidl-rs loads profiles through the LML (LutaML) realization via
//! the sealed parsanol artifact; it exposes no public YAML profile
//! loader, so profile_yaml_ms is reported as null and the LML load is
//! the measured load path (the Ruby/TS/Py legs assert the YAML and LML
//! realizations produce identical labels).
//!
//! Prints one METRICS {...} JSON line; writes the sorted label map
//! ({id: [local, global], ...}, compact, sorted keys) to sink.json.

use std::collections::BTreeMap;
use std::time::Instant;

use serde::Deserialize;
use serde_json::json;

#[derive(Deserialize)]
struct RawTree {
    root: RawElement,
}

#[derive(Deserialize)]
struct RawElement {
    #[serde(rename = "type")]
    etype: String,
    #[serde(default)]
    id: String,
    #[serde(default)]
    context: Option<String>,
    #[serde(default)]
    children: Vec<RawElement>,
}

impl From<&RawElement> for kaleidl::Element {
    fn from(raw: &RawElement) -> kaleidl::Element {
        kaleidl::Element {
            etype: raw.etype.clone(),
            id: raw.id.clone(),
            context: raw.context.clone(),
            // The bench tree carries no prose definitions, explicit
            // numbers or cross-element references.
            definition: None,
            number: None,
            target: None,
            children: raw.children.iter().map(Into::into).collect(),
        }
    }
}

fn count(raw: &RawElement) -> usize {
    1 + raw.children.iter().map(count).sum::<usize>()
}

fn best_of(reps: usize, mut f: impl FnMut()) -> f64 {
    let mut best = f64::INFINITY;
    for _ in 0..reps {
        let t = Instant::now();
        f();
        let elapsed = t.elapsed().as_secs_f64();
        if elapsed < best {
            best = elapsed;
        }
    }
    best
}

fn main() {
    let t0 = Instant::now();
    let args: Vec<String> = std::env::args().collect();
    let profile_lml_path = &args[1];
    let tree_path = &args[2];
    let iterations: usize = args.get(3).map(|s| s.parse().unwrap()).unwrap_or(2000);
    let warmup: usize = args.get(4).map(|s| s.parse().unwrap()).unwrap_or(100);
    let sink_path = args.get(5);

    // AOT static init: no import phase to charge.
    let t_import = t0;

    // -- profile load --------------------------------------------------
    let lml_source = std::fs::read_to_string(profile_lml_path).unwrap();
    let reps = 5;
    let profile = kaleidl::load_lml(&lml_source).unwrap();
    let t_lml = best_of(reps, || {
        kaleidl::load_lml(&lml_source).unwrap();
    });

    let raw_tree: RawTree = serde_json::from_str(
        &std::fs::read_to_string(tree_path).unwrap(),
    )
    .unwrap();
    let node_count = count(&raw_tree.root);
    let tree = kaleidl::Element::from(&raw_tree.root);
    let t_profile = Instant::now();

    fn sink_of(engine: &kaleidl::Engine) -> String {
        let sorted: BTreeMap<&String, [&String; 2]> = engine
            .labels
            .iter()
            .map(|(k, v)| (k, [&v.value, &v.reference]))
            .collect();
        serde_json::to_string(&sorted).unwrap()
    }

    // -- startup: first label ------------------------------------------
    let mut engine = kaleidl::Engine::new(profile, Default::default()).unwrap();
    let _first = engine.label(&tree).unwrap();
    let t_first_label = Instant::now();
    let labeled = engine.labels.len();
    let sink_yaml = sink_of(&engine);

    // -- labeling throughput -------------------------------------------
    for _ in 0..warmup {
        engine.label(&tree).unwrap();
    }
    let best = best_of(3, || {
        for _ in 0..iterations {
            engine.label(&tree).unwrap();
        }
    });
    let label_ms = best / iterations as f64 * 1000.0;

    if let Some(path) = sink_path {
        std::fs::write(path, sink_yaml).unwrap();
    }

    println!(
        "{}",
        json!({
            "engine": "kaleidl-rs",
            "node_count": node_count,
            "labeled": labeled,
            "profile_yaml_ms": serde_json::Value::Null,
            "profile_lml_ms": (t_lml * 1000.0 * 1000.0).round() / 1000.0,
            "label_ms": (label_ms * 10000.0).round() / 10000.0,
            "labels_per_sec": (labeled as f64 / (label_ms / 1000.0)).round() as i64,
            "iterations": iterations,
            "startup_ms": {
                "t_script_to_import": 0.0,
                "t_profile_load": ((t_profile - t_import).as_secs_f64() * 1000.0 * 10.0).round() / 10.0,
                "t_first_label": ((t_first_label - t_profile).as_secs_f64() * 1000.0 * 10.0).round() / 10.0,
            },
            "lml_parity": "yaml-unavailable-in-rs",
        })
    );
}
