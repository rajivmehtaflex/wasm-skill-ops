// Sandboxed WASI greeting tool.
//
// SECURITY: The real isolation boundary is the WASI capability sandbox. Wasmtime is
// invoked with NO --dir / -S / --env flags, so this guest has zero filesystem,
// environment, and network authority regardless of input. The allowlist below is
// defense-in-depth, not the primary control.
use std::env;

/// Defense-in-depth input allowlist: non-empty, <=64 chars, must START with an
/// alphanumeric (so the value can never be parsed as a wasmtime CLI flag), with
/// the rest in [A-Za-z0-9 _.-].
fn is_valid_name(s: &str) -> bool {
    if s.is_empty() || s.len() > 64 {
        return false;
    }
    let mut chars = s.chars();
    if !chars.next().unwrap().is_ascii_alphanumeric() {
        return false;
    }
    chars.all(|c| c.is_ascii_alphanumeric() || matches!(c, ' ' | '_' | '.' | '-'))
}

fn main() {
    let args: Vec<String> = env::args().collect();

    println!("--- WASI Secure Skill Wrapper Active ---");

    if args.len() > 1 {
        let agent_input = &args[1];

        if !is_valid_name(agent_input) {
            eprintln!("[Access Denied] Input rejected by guest sandbox allowlist.");
            std::process::exit(1);
        }

        println!(
            "Execution State: Success. Hello, {}! Execution successfully sandboxed.",
            agent_input
        );
    } else {
        println!(
            "Execution State: Idle. Hello from the WASI Isolated Engine! No agent arguments provided."
        );
    }

    println!("-----------------------------------------");
}
