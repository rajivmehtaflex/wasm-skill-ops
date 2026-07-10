# Architecture

## Why WASI over Docker

| Property | WASI (Wasmtime) | Docker container |
|---|---|---|
| Speed | 80–95% native, zero JIT warmup | Native, but heavier |
| Cold start | 1–5ms | 50–500ms |
| Memory / instance | ~1MB | 10MB+ |
| Default authority | **Zero** (capability-based) | Broad (depends on image) |

Wasm's capability model means a guest starts with no access to the host; every capability
(filesystem dir, env var, network socket) must be granted explicitly. This makes it a strong
fit for running agent-generated or agent-supplied input safely.

## Security model

- **Primary control** — `run_skill.py` runs `wasmtime run <wasm> <input>` with **no**
  `--dir`, `-S`, or `--env`. The guest therefore has no filesystem, environment, or network
  access regardless of what input it receives.
- **Defense-in-depth** — input is validated against an allowlist
  (`^[A-Za-z0-9][A-Za-z0-9 _.-]{0,63}$`, must **start with an alphanumeric**) in both the
  Rust guest (`main.rs`) and the Python bridge (`run_skill.py`). The alphanumeric-start rule
  means the value can never be parsed as a wasmtime CLI flag, so it is passed directly with
  **no `--` separator** — Wasmtime 46 passes every token after the module verbatim to the
  guest, so a literal `--` would leak into `argv[1]`.
- **Resource limit** — a 2s subprocess timeout terminates runaway execution.

## 2026 WASI limitations (from the blueprint)

1. **No native multithreading** — server-side WASI lacks a parallel compute model; keep
   CPU-parallel workloads in native binaries.
2. **Cumulative memory overhead** — a single instance is tiny (~1MB), but thousands of
   isolated instances hit minimum-footprint overhead faster than a shared runtime.
3. **No direct DOM / bare-metal IO** — capability sandboxing blocks direct hardware or deep
   OS thread access.
4. **Debugging lags native** — run skill logic via `cargo test` natively before compiling to
   `wasm32-wasip1`.

## Note on the component model

The blueprint's Section 1 describes the WebAssembly Component Model (WIT) and composed
multi-language components. This repo deliberately uses the pragmatic, well-supported
`wasm32-wasip1` target (Preview 1) via plain `cargo build`, which Wasmtime runs natively.
Adopting the component model (`wasm32-wasip2` / `cargo-component`) is a future extension, not
a requirement for secure skill execution.

## Workflow diagram

See [`workflow-diagram.md`](./workflow-diagram.md) for an ASCII diagram of the
complete end-to-end pipeline — from Rust source compilation to `.wasm` binary,
skill wrapping, and agent invocation.
