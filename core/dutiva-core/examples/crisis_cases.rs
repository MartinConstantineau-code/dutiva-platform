//! Prints the recall set's expected signals as the rule computes them,
//! one JSON array on stdout. `tool/gen_crisis.dart` runs this so the
//! export's cases carry the core's own answers, not a third
//! implementation's; a drift between the data and the rule fails here
//! first (the cases in `src/data/crisis.json` are the contract).

#[cfg(feature = "safety")]
fn main() {
    let data: serde_json::Value =
        serde_json::from_str(dutiva_core::safety::SOURCE).expect("crisis.json is sound");
    let cases = data["cases"].as_array().expect("cases is an array");
    // Booleans only, positionally: the export keeps each input from the
    // source file — piping text through stdout would mangle it on hosts
    // whose console is not UTF-8.
    let out: Vec<serde_json::Value> = cases
        .iter()
        .map(|c| {
            let text = c["in"].as_str().expect("case input is a string");
            let s = dutiva_core::crisis_signal(text);
            serde_json::json!([s.self_harm, s.others])
        })
        .collect();
    println!("{}", serde_json::to_string(&out).expect("cases serialize"));
}

#[cfg(not(feature = "safety"))]
fn main() {}
