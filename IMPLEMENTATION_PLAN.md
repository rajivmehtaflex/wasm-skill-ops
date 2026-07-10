# Implementation Plan — `wasm-skill-ops`

An isolated **WASI (WebAssembly)** skill wrapper for agent-generated code, based on the
*Hermes WASI Automation Blueprint*, hardened and packaged as a multi-skill operations repo.

---

## 1. Context

The *Hermes WASI Automation Blueprint* describes running agent-supplied input inside a
sandboxed Wasm module (via Wasmtime) instead of a Docker container — near-native speed,
1–5ms cold starts, ~1MB/instance footprint, and a strict capability boundary (the guest
gets zero filesystem / environment / network authority unless explicitly granted).

The blueprint is a sound architecture but ships three real defects we are fixing:
1. The in-guest input check is a bypassable substring **denylist** (`../`, `/etc`) that also
   produces false positives.
2. The `SKILL.md` code fence is never closed (broken markdown).
3. The security test only passes because the denylist happens to match the exact payload
   (`../../etc/passwd`) — it does not meaningfully prove the boundary.

This repo implements the blueprint faithfully, hardens those defects, makes the skill
loadable in **Claude Code**, and structures everything so additional WASI skills can be
added later with no restructuring.

---

## 2. Locked decisions (from brainstorming)

| Decision | Choice |
|---|---|
| Fidelity | **Harden defects** — keep architecture, fix the 3 issues above. Stay on `wasm32-wasip1`. |
| Build target | **Build & test on this host** — install rustup + wasm32-wasip1 + wasmtime here, compile, run the suite. |
| Skill format | **Claude Code skill** — `SKILL.md` with YAML frontmatter, loadable at `/content/.claude/skills/`. |
| Ops scope | **Multi-skill scaffold** — repo layout + `Makefile` orchestrating provision → build → test → run. |

This host is **Ubuntu 22.04** (the blueprint's exact target), network-reachable, with
`build-essential` + `libssl-dev` + `make` already present. Rust/Wasmtime are **not** installed
yet — `make provision` installs them.

---

## 3. Folder structure

```
/content/wasm-skill-ops/
├── README.md                      # overview, quickstart, architecture summary
├── IMPLEMENTATION_PLAN.md         # this document
├── Makefile                       # provision / build / test / run / install-skill / clean
├── .gitignore                     # ignore target/, *.wasm built artifacts, __pycache__
├── skills/                        # one self-contained dir per WASI skill
│   └── hello-wasi/                # the blueprint skill (first of N)
│       ├── SKILL.md               # Claude Code skill manifest (frontmatter + body)
│       ├── run_skill.sh           # POSIX shell bridge
│       ├── Cargo.toml             # crate name == dir name == wasm binary name
│       └── src/
│           └── main.rs            # sandboxed tool logic (allowlist-validated)
├── tooling/
│   ├── provision.sh               # idempotent, non-interactive toolchain install
│   └── validate.sh <skill>        # end-to-end test suite (direct + bridge + security)
└── docs/
    └── architecture.md            # WASI-over-Docker rationale, security model, limitations
```

**Why this layout:** each `skills/<name>/` is a complete, independently buildable unit
(Cargo crate + bridge + manifest), so adding a skill = dropping a new directory. Shared
concerns (provisioning, validation, build orchestration) live in `tooling/` and the
`Makefile`, not duplicated per skill. Skill **directory name == crate name == wasm binary
name**, which lets `validate.sh` and the `Makefile` derive paths generically.

---

## 4. Components (file-by-file)

### 4.1 `skills/hello-wasi/src/main.rs` (hardened)
- Accepts one arg (a "name"); prints a sandboxed greeting.
- **Allowlist validation** (defense-in-depth): non-empty, ≤64 chars, **must start
  alphanumeric**, rest `[A-Za-z0-9 _.-]`. Reject anything else with exit code 1 + stderr
  message.
- Real isolation is **not** this check — it is the WASI capability sandbox (Wasmtime is
  invoked with no `--dir` / `-S` / `--env`, so the guest has zero FS/env/net authority).
  The guest check is belt-and-suspenders.
- Logic skeleton:
  ```rust
  fn is_valid_name(s: &str) -> bool {
      if s.is_empty() || s.len() > 64 { return false; }
      let mut c = s.chars();
      c.next().unwrap().is_ascii_alphanumeric()                 // must start alnum
          && c.all(|ch| ch.is_ascii_alphanumeric() || matches!(ch, ' ' | '_' | '.' | '-'))
  }
  // main: collect args; if arg present and !is_valid_name -> eprintln + exit(1);
  //       else print greeting.
  ```

### 4.2 `skills/hello-wasi/run_skill.sh` (bridge, POSIX shell)
- Resolves the `.wasm` path **relative to its own location** (no hardcoded `~/hermes...`).
- Re-validates the input with the same allowlist (regex) **before** invoking Wasmtime.
- Invokes `wasmtime run <wasm> <name>` (no `--` separator — the validated name can't start
  with `-`, so it can't be parsed as a wasmtime flag) with **no capability flags** and a
  **2s timeout**.
- Exit codes: `0` success, `124` timeout, otherwise propagate the guest/runtime code.
- Key shape:
  ```python
  WASM = os.path.join(HERE, "target/wasm32-wasip1/release/hello-wasi.wasm")
  NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 _.\-]{0,63}$")   # must start alnum
  cmd = ["wasmtime", "run", WASM, name]                          # no "--": validated name can't be a flag
  subprocess.run(cmd, capture_output=True, text=True, timeout=2.0, check=True)
  ```

### 4.3 `skills/hello-wasi/SKILL.md` (Claude Code format)
- YAML frontmatter: `name: hello-wasi` + a one-line `description` (trigger-oriented).
- Body: `## Description`, `## Usage / Prompts`, `## Execution Mapping` with a **closed**
  bash fence invoking the bridge by absolute path:
  ```bash
  /content/wasm-skill-ops/skills/hello-wasi/run_skill.sh "{name}"
  ```

### 4.4 `tooling/provision.sh` (idempotent, non-interactive)
- Detects root (`SUDO=""` if uid 0, else `sudo -E`) so it works on this root container.
- Installs apt deps only as needed; installs rustup (sh.rustup.rs) if `cargo` missing;
  `rustup target add wasm32-wasip1`; installs Wasmtime (wasmtime.dev/install.sh) if missing.
- Sources `~/.cargo/env`, exports `~/.wasmtime/bin` on PATH, prints versions at the end.

### 4.5 `tooling/validate.sh <skill>` (meaningful tests)
Four checks, all asserting concrete outcomes:
1. **Direct Wasmtime run** (valid input) → exit 0, stdout contains `Success`.
2. **Python bridge** (valid input) → exit 0, stdout contains `Success`.
3. **Security (negative)** — `../../etc/passwd` rejected → bridge exits non-zero.
4. **Security (positive)** — a valid multiword name (`Ada Lovelace`) still accepted → exit 0.

### 4.6 `Makefile`
Top of file sets PATH so recipes find the freshly-installed binaries:
```make
export PATH := $(HOME)/.cargo/bin:$(HOME)/.wasmtime/bin:$(PATH)
SKILL ?= hello-wasi
```
Targets:
- `provision` → `./tooling/provision.sh`
- `build` → loop `skills/*/` with a `Cargo.toml`, `cargo build --target wasm32-wasip1 --release` in each
- `test` → loop `skills/*/`, run `./tooling/validate.sh <name>`
- `run` → `./skills/$(SKILL)/run_skill.sh "$(NAME)"` (`NAME=...` on the command line)
- `install-skill` → `mkdir -p /content/.claude/skills && ln -sfn $(CURDIR)/skills/$(SKILL) /content/.claude/skills/$(SKILL)`
- `clean` → `cargo clean` in each skill dir

### 4.7 Supporting files
- `README.md` — quickstart (`make provision && make build && make test`), architecture summary.
- `.gitignore` — `target/`, `*.wasm`, `__pycache__/`.
- `docs/architecture.md` — WASI-over-Docker rationale, the capability-sandbox security model,
  and the blueprint's 2026 WASI limitations (no multithreading, cumulative footprint at scale,
  no bare-metal IO, weaker debug UX). Notes that the component-model/WIT framing in the
  blueprint's Section 1 is **not** exercised here (we use the pragmatic, well-supported
  `wasm32-wasip1` target).

---

## 5. Security model

| Layer | Control |
|---|---|
| Primary | **WASI capability sandbox** — Wasmtime invoked with no `--dir` / `-S` / `--env`. Guest cannot touch the host filesystem, environment, or network **regardless of input**. |
| Defense-in-depth | Allowlist (`^[A-Za-z0-9]…`, must start alphanumeric) in **both** guest and bridge. The start-alphanumeric rule means the input can't be parsed as a wasmtime flag — hence no `--` separator. |
| Resource limit | 2s subprocess timeout kills runaway execution. |
| Reproducibility | `--release` deterministic build; built artifacts gitignored, rebuilt from source. |

---

## 6. Ordered implementation steps

1. Scaffold the tree above (dirs, `.gitignore`, `README.md`, `docs/architecture.md`).
2. Write `skills/hello-wasi/Cargo.toml`, `src/main.rs` (hardened), `run_skill.sh`, `SKILL.md`.
3. Write `tooling/provision.sh`, `tooling/validate.sh`, and the `Makefile`.
4. **Verify end-to-end on this host** (§7).
5. `make install-skill` to expose it under `/content/.claude/skills/`.

> Step 4 installs the Rust/Wasm toolchain (rustup + wasm32-wasip1 + Wasmtime) on this
> machine and compiles. This is the heavy step — I'll run it only after you approve the plan.

---

## 7. Verification (end-to-end, on this host)

```bash
cd /content/wasm-skill-ops
make provision                       # installs rustup, wasm32-wasip1, wasmtime
make build                           # compiles skills/hello-wasi -> hello-wasi.wasm
make test                            # validate.sh: direct + bridge + security(neg & pos)
make run SKILL=hello-wasi NAME=Ada   # prints the sandboxed greeting
make install-skill                   # links into /content/.claude/skills/hello-wasi
ls -l /content/.claude/skills/hello-wasi   # confirm symlink target
```
Expected: `make test` prints `=== PIPELINE VERIFICATION COMPLETE ===` with all 4 checks PASS.

---

## 8. Risks / gotchas

- **PATH across Make recipes** — each recipe line runs in a fresh shell, so PATH is set at
  the top of the `Makefile` (not relied upon from a profile). Mitigated.
- **Wasmtime location** — installer places the binary at `~/.wasmtime/bin/wasmtime`; PATH
  above covers it.
- **First `cargo build` for `wasm32-wasip1`** compiles `std` for the target (network + ~30–60s).
  One-time cost; subsequent builds are fast.
- **Crate/binary name** must equal the skill dir name (`hello-wasi`) so `validate.sh` derives
  `hello-wasi.wasm` correctly.
- **`run_skill.sh` stays POSIX-shell-only** (sh + grep + timeout) — no Python/venv needed — keeps the bridge dependency-free.
- **Root container** — `provision.sh` detects uid 0 and drops `sudo`, since `sudo` may be absent.
- **`--` separator leaks into guest argv** *(resolved during implementation)* — Wasmtime 46
  passes every token after the module verbatim to the guest as a WASI CLI argument; a literal
  `--` lands in `argv[1]`, so `wasmtime run wasm -- Ada` printed `Hello, --!`. Fixed by passing
  the validated name directly (`wasmtime run wasm <name>`) and requiring it to start with an
  alphanumeric, which guarantees it can't be misparsed as a wasmtime flag. `validate.sh` tests
  1 and 4 now assert the **actual name** round-trips, so this class of bug is caught.

---

## 9. Out of scope

- Component-model / WIT / `wasm32-wasip2` / `cargo-component` (blueprint over-claims this; not used).
- `wasi-http` / networked skills.
- A skill registry, CI pipeline, or multi-target deploy (the "full ops platform" option was not chosen).
