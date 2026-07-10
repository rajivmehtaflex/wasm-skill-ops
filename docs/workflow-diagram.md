# WASI Skill Workflow — End-to-End ASCII Diagram

This diagram shows the complete lifecycle: from Rust source compilation to
`.wasm` binary, wrapping it as a skill, and invocation by an Agentic AI.

---

## Full Pipeline Overview

```
┌─────────────────────────────────────────────────────────────────────────┐
│                        PROVISION (one-time)                            │
│                        ═════════════════════                           │
│  make provision                                                        │
│  ├── tooling/provision.sh                                              │
│  │   ├── apt-get install (curl, git, build-essential, ...)            │
│  │   ├── rustup install  →  ~/.cargo/bin/{cargo,rustc,rustup}         │
│  │   ├── rustup target add wasm32-wasip1                              │
│  │   └── wasmtime install  →  ~/.wasmtime/bin/wasmtime               │
│  │                                                                     │
│  └── Result: toolchain ready on host                                   │
└───────────────────────────┬─────────────────────────────────────────────┘
                            │
                            ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                          BUILD (per skill)                             │
│                          ══════════════════                            │
│  make build                                                            │
│  ├── for each skills/<name>/ containing Cargo.toml:                    │
│  │                                                                     │
│  │   skills/<name>/                                                    │
│  │   ├── Cargo.toml          (crate name == dir name == wasm name)     │
│  │   └── src/main.rs         (sandboxed guest logic)                   │
│  │         │                                                           │
│  │         │  cargo build --target wasm32-wasip1 --release             │
│  │         ▼                                                           │
│  │   skills/<name>/target/wasm32-wasip1/release/<name>.wasm            │
│  │                                                                     │
│  └── Result: compiled .wasm binary per skill                           │
└───────────────────────────┬─────────────────────────────────────────────┘
                            │
                            ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                      SKILL WRAP (per skill)                            │
│                      ═══════════════════════                           │
│                                                                        │
│  A "skill" is a self-contained directory with 3+ files:                │
│                                                                        │
│  skills/<name>/                                                        │
│  ├── Cargo.toml              ─ ┐  (build config)                       │
│  ├── src/main.rs             ─┘  (Rust guest source)                   │
│  ├── target/.../<name>.wasm   ─ ┐  (compiled binary, gitignored)       │
│  ├── run_skill.py            ─┤  (Python bridge, stdlib-only)          │
│  └── SKILL.md                ─┘  (agent manifest: YAML frontmatter)    │
│                                                                        │
│  ┌─────────────────┐   ┌──────────────────┐   ┌────────────────────┐  │
│  │  <name>.wasm    │   │  run_skill.py    │   │  SKILL.md          │  │
│  │  (sandbox guest)│   │  (bridge layer)  │   │  (agent manifest)  │  │
│  │                 │   │                  │   │                    │  │
│  │  • Rust compiled│   │  • Validates     │   │  • name: <name>    │  │
│  │    to wasm32-   │   │    input (regex) │   │  • description:    │  │
│  │    wasip1       │   │  • Invokes       │   │    trigger text    │  │
│  │  • Allowlist    │   │    wasmtime with │   │  • Execution       │  │
│  │    validation   │   │    ZERO caps     │   │    Mapping (bash)  │  │
│  │    (defense in  │   │  • 2s timeout    │   │                    │  │
│  │    depth)       │   │  • stdlib only   │   │                    │  │
│  └─────────────────┘   └──────────────────┘   └────────────────────┘  │
│                                                                        │
│  Install (expose to agent):                                            │
│  make install-hermes   →  ~/.hermes/skills/wasm/<name> (symlink)       │
│  make install-skill    →  /content/.claude/skills/<name> (symlink)     │
└───────────────────────────┬─────────────────────────────────────────────┘
                            │
                            ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                    AGENT INVOCATION (runtime)                          │
│                    ════════════════════════════                        │
│                                                                        │
│  ┌──────────────┐    reads     ┌──────────────┐    calls     ┌───────┐ │
│  │  Agentic AI  │─────────────▶│   SKILL.md   │─────────────▶│ Agent │ │
│  │  (Claude /   │              │  (manifest)  │              │ calls │ │
│  │   Hermes)    │              └──────────────┘              │bridge │ │
│  └──────────────┘                                            └───┬───┘ │
│      ▲                                                           │     │
│      │                                                           ▼     │
│      │  ┌──────────────────────────────────────────────────────────┐  │
│      │  │              run_skill.py "<input>"                      │  │
│      │  │                                                        │  │
│      │  │  1. Validate input against allowlist regex              │  │
│      │  │     ^[A-Za-z0-9][A-Za-z0-9 _.-]{0,63}$                  │  │
│      │  │     └─ REJECT → exit(1), "Access Denied"                │  │
│      │  │                                                        │  │
│      │  │  2. Invoke wasmtime (ZERO host capabilities):           │  │
│      │  │     wasmtime run <name>.wasm <input>                    │  │
│      │  │     (no --dir, no -S, no --env)                        │  │
│      │  │                                                        │  │
│      │  │     ┌─────────────────────────────────────────────┐     │  │
│      │  │     │         WASMTIME SANDBOX                    │     │  │
│      │  │     │  ┌───────────────────────────────────────┐  │     │  │
│      │  │     │  │       .wasm GUEST MODULE              │  │     │  │
│      │  │     │  │                                       │  │     │  │
│      │  │     │  │  • argv[1] = <input>                  │  │     │  │
│      │  │     │  │  • Guest re-validates (allowlist)     │  │     │  │
│      │  │     │  │  • Computes result (greeting, etc.)   │  │     │  │
│      │  │     │  │  • Writes to stdout/stderr            │  │     │  │
│      │  │     │  │                                       │  │     │  │
│      │  │     │  │  ✗ NO filesystem access               │  │     │  │
│      │  │     │  │  ✗ NO environment variables           │  │     │  │
│      │  │     │  │  ✗ NO network sockets                 │  │     │  │
│      │  │     │  └───────────────────────────────────────┘  │     │  │
│      │  │     │  • 2s timeout enforced by bridge            │     │  │
│      │  │     └─────────────────────────────────────────────┘     │  │
│      │  │                                                        │  │
│      │  │  3. Capture stdout/stderr, propagate exit code          │  │
│      │  └───────────────────────┬──────────────────────────────────┘  │
│      │                          │                                     │
│      └──────────────────────────┘                                     │
│         (stdout returned to agent)                                    │
│                                                                        │
│  Exit codes:                                                           │
│    0   → success (output is the guest's stdout)                        │
│    1   → input rejected by allowlist (guest or bridge)                 │
│    124 → timeout (runaway execution killed)                            │
│    N   → guest runtime error (propagated)                              │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## Compact Flow (one-liner per stage)

```
Rust source ──cargo build──▶ .wasm binary ──wrap with──▶ Skill directory ──agent reads──▶ invocation
                                                                                         │
  src/main.rs    wasm32-wasip1    target/.../      run_skill.py     SKILL.md      Agentic AI
  Cargo.toml     --release        <name>.wasm      (bridge)         (manifest)    calls bridge
```

---

## Security Boundary Detail

```
                    INPUT VALIDATION (defense-in-depth)
                    ════════════════════════════════════

  Agent input ──▶ run_skill.py ──▶ wasmtime CLI ──▶ .wasm guest
                   │                  │                  │
                   │ regex check      │ no --dir         │ regex check
                   │ ^[A-Za-z0-9]     │ no -S            │ (same pattern)
                   │ [A-Za-z0-9 _.-]  │ no --env         │
                   │ {0,63}$          │                  │
                   │                  │                  │
                   ▼                  ▼                  ▼
                 Layer 1            Layer 2            Layer 3
               (bridge)        (capability       (guest allowlist)
                                sandbox ← PRIMARY)
```

---

## Adding a New Skill

```
1. mkdir skills/<new-name>/
2. Create Cargo.toml       (name = "<new-name>")
3. Create src/main.rs      (your sandboxed logic + allowlist)
4. Create run_skill.py     (copy from hello-wasi, update WASM_PATH)
5. Create SKILL.md         (name, description, execution mapping)
6. make build              → compiles <new-name>.wasm
7. make test               → runs validate.sh <new-name>
8. make install-hermes     → symlinks into ~/.hermes/skills/wasm/
   make install-skill      → symlinks into /content/.claude/skills/
```

---

## Makefile Target Map

```
make provision ──▶ tooling/provision.sh ──▶ rustup + wasm32-wasip1 + wasmtime
make build     ──▶ cargo build (per skill) ──▶ .wasm binaries
make test      ──▶ tooling/validate.sh (per skill) ──▶ 4 checks each
make run       ──▶ python3 skills/<name>/run_skill.py "<input>"
make install-* ──▶ symlinks skill into agent's discovery path
make clean     ──▶ cargo clean (per skill)
```
