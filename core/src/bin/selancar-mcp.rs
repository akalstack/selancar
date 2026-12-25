//! Lets another AI app on this computer work in Selancar. See `selancar_ai::outside`.

fn main() {
    match std::env::args_os().nth(1).filter(|a| !a.to_string_lossy().starts_with('-')) {
        Some(pass) => selancar_ai::outside::bridge::run(std::path::Path::new(&pass), std::io::stdin(), Box::new(std::io::stdout())),
        None => eprintln!("An AI app starts this program to work in Selancar. Connect one in Selancar's Settings, under Other AI apps."),
    }
}
