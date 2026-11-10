//! `cargo run -p dutiva-uniffi-bindgen -- generate --library <libdutiva_uniffi> --language kotlin|swift --out-dir <dir>`

fn main() {
    uniffi::uniffi_bindgen_main();
}
