#!/usr/bin/env python3
"""Executor bridge: launch the sandboxed WASI guest via Wasmtime.

Zero host capabilities are granted (no --dir / -S / --env) — only stdout/stderr.
The guest's own allowlist is mirrored here as defense-in-depth.
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
WASM_PATH = os.path.join(HERE, "target", "wasm32-wasip1", "release", "hello-wasi.wasm")
# Must start with an alphanumeric so the value can never be parsed as a wasmtime
# CLI flag — we therefore pass it directly with no `--` separator (wasmtime passes
# every token after the module verbatim to the guest, so a literal `--` would leak
# into argv[1]; see docs/architecture.md).
NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 _.\-]{0,63}$")
TIMEOUT_S = 2.0


def run_wasi_tool(name: str) -> None:
    if not os.path.exists(WASM_PATH):
        print(f"[CRITICAL ERROR] Compiled WASI binary missing at {WASM_PATH}", file=sys.stderr)
        sys.exit(1)

    if not NAME_RE.match(name):
        print("[Access Denied] Input rejected by bridge allowlist.", file=sys.stderr)
        sys.exit(1)

    # Zero host capabilities: stdout/stderr only (no --dir / -S / --env). The name
    # is validated to start with an alphanumeric, so it cannot be parsed as a
    # wasmtime flag and is passed directly (no `--` separator).
    cmd = ["wasmtime", "run", WASM_PATH, name]

    try:
        result = subprocess.run(
            cmd, capture_output=True, text=True, timeout=TIMEOUT_S, check=True
        )
        print(result.stdout, end="")
    except subprocess.TimeoutExpired:
        print(
            "[SANDBOX VIOLATION] Execution timed out. Terminating runaway process.",
            file=sys.stderr,
        )
        sys.exit(124)
    except subprocess.CalledProcessError as e:
        print(
            f"[EXECUTION FAILURE] Sandbox or runtime error (exit {e.returncode}): {e.stderr}",
            file=sys.stderr,
        )
        sys.exit(e.returncode)


if __name__ == "__main__":
    value = sys.argv[1] if len(sys.argv) > 1 else "Hermes-Autonomous-Core"
    run_wasi_tool(value)
