# wasm-skill-ops

Isolated **WASI (WebAssembly)** skill execution for agents. Agent-supplied input runs inside
a sandboxed Wasm module via [Wasmtime](https://wasmtime.dev) — near-native speed, 1–5ms cold
starts, and a strict capability boundary (the guest has zero filesystem / environment /
network authority unless explicitly granted). Based on the *Hermes WASI Automation Blueprint*,
hardened and structured for multiple skills.

## Quickstart

```bash
make provision      # install rustup + wasm32-wasip1 + wasmtime (one-time)
make build          # compile every skill under skills/
make test           # run the validation suite for every skill
make run SKILL=hello-wasi NAME=Ada
make install-hermes # symlink skill(s) into ~/.hermes/skills/wasm/ for Hermes Agent
make install-skill  # symlink skill(s) into /content/.claude/skills/ for Claude Code
```

> `install-hermes` and `install-skill` are independent — run either or both.
> Hermes discovers the skill via `hermes skills list`; reload with `/reload-skills` in-session.

## Layout

```
skills/<name>/      # one self-contained, buildable WASI skill per directory
  SKILL.md          # Claude Code skill manifest (frontmatter + body)
  run_skill.py      # Python executor bridge -> wasmtime
  Cargo.toml
  src/main.rs       # sandboxed guest logic
tooling/            # provision.sh, validate.sh
Makefile            # provision / build / test / run / install-skill / clean
docs/architecture.md
```

Adding a skill: drop a new `skills/<name>/` (dir name == crate name == wasm binary name).
`make build` / `make test` pick it up automatically.

## Security model

The primary isolation is the **WASI capability sandbox**: `run_skill.py` invokes
`wasmtime run <wasm> -- <input>` with no `--dir` / `-S` / `--env`, so the guest cannot touch
the host filesystem, environment, or network **regardless of input**. An input allowlist in
both the guest and the bridge is defense-in-depth. A 2s timeout bounds runaway execution.

See `docs/architecture.md` for the full rationale and 2026 WASI limitations.
