# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A multi-skill operations repo for running **agent-supplied input inside isolated WASI
(WebAssembly) sandboxes** via [Wasmtime](https://wasmtime.dev). Each skill is a small Rust
program compiled to `wasm32-wasip1`, launched by a Python bridge. Based on the *Hermes WASI
Automation Blueprint*. See `IMPLEMENTATION_PLAN.md` for design and `docs/architecture.md`
for the security model and WASI-over-Docker rationale.

## Commands

Everything is driven by the `Makefile` (it sets `PATH` to include `~/.cargo/bin` and
`~/.wasmtime/bin` at the top, so recipes find the toolchain without sourcing a profile):

```bash
make provision                     # one-time: install rustup + wasm32-wasip1 + wasmtime (idempotent)
make build                         # compile every skill under skills/* to wasm32-wasip1/release
make test                          # run tooling/validate.sh for every skill
./tooling/validate.sh hello-wasi   # validate a single skill directly (skips the make glob)
make run SKILL=hello-wasi NAME="Ada Lovelace"   # invoke one skill's bridge
make install-skill                 # symlink skills/hello-wasi into /content/.claude/skills (Claude Code)
make install-skill SKILL=<name>    # same, for a different skill
make clean                         # cargo clean in every skill
```

First `make build` after provisioning compiles `std` for the wasm target (one-time, ~30–60s);
later builds are sub-second. When invoking scripts directly instead of via `make`, export
`PATH="$HOME/.cargo/bin:$HOME/.wasmtime/bin:$PATH"` first.

## Architecture

**Skill = directory.** Each `skills/<name>/` is a self-contained, independently buildable unit:
`Cargo.toml` + `src/main.rs` (the sandboxed guest) + `run_skill.sh` (the bridge) + `SKILL.md`
(the Claude Code manifest). `make build` / `make test` glob `skills/*/` that contain a
`Cargo.toml`, so adding a skill is just dropping a new directory — there is no registry to edit.

**Load-bearing name convention:** *skill directory name == Cargo crate `name` == wasm binary
name.* `tooling/validate.sh` and the build flow derive `target/wasm32-wasip1/release/<name>.wasm`
from the directory name. Rename one without the others and build/test silently break.

**Execution flow:** `SKILL.md` → Claude Code calls `run_skill.sh "<input>"` → the bridge
validates input, then runs `wasmtime run <wasm> <input>` and streams stdout/stderr.

## Critical invariants

- **The WASI capability sandbox is the real security boundary, not the input check.** `run_skill.sh`
  invokes Wasmtime with **no `--dir` / `-S` / `--env`**, so the guest has zero filesystem,
  environment, and network authority *regardless of input*. The allowlist is defense-in-depth.
  If a skill ever needs FS/env/net access, that must be an explicit, justified capability grant —
  it changes the threat model and should be reviewed.

- **Never pass a `--` separator to wasmtime.** Wasmtime 46 passes every token after the module
  *verbatim* to the guest as a WASI CLI argument, so `wasmtime run x.wasm -- Ada` puts `--` into
  `argv[1]` (prints `Hello, --!`). The bridge passes the validated name **directly** with no `--`.
  This is only safe because **input is validated to start with an alphanumeric** — it can never be
  parsed as a wasmtime flag. Any new skill that accepts input must preserve both rules (alphanumeric-start
  validation + pass-through, no `--`). `validate.sh` tests assert the *actual input* round-trips, so
  regressions here are caught.

- **`run_skill.sh` stays POSIX-shell-only** (sh + grep + timeout) — no Python or pip dependencies.

- **Target is `wasm32-wasip1` (Preview 1)** via plain `cargo build`. The component model / WIT /
  `wasm32-wasip2` / `cargo-component` is deliberately *not* used here (the blueprint over-claims it);
  see `docs/architecture.md`. Don't "modernize" to the component model without an explicit decision.

## Platform

This host is the blueprint's target (headless Ubuntu 22.04, x86_64). The toolchain installs
per-user under `$HOME/.cargo` and `$HOME/.wasmtime`; built artifacts live under each skill's
`target/` (gitignored).
