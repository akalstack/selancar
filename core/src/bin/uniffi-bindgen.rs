//! Writes the Swift side of the core. Used by scripts/build-apple.sh.

fn main() {
    uniffi::uniffi_bindgen_swift()
}
