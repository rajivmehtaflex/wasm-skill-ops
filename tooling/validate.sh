#!/usr/bin/env bash
# End-to-end validation for a single WASI skill.
#   ./tooling/validate.sh [skill-name]   (default: hello-wasi)
set -euo pipefail

SKILL="${1:-hello-wasi}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKILL_DIR="$ROOT/skills/$SKILL"
WASM="$SKILL_DIR/target/wasm32-wasip1/release/$SKILL.wasm"

if [ ! -f "$WASM" ]; then
    echo "[FATAL] $WASM not found — run 'make build' first." >&2
    exit 1
fi

PASS=0
FAIL=0
pass() { echo "  PASS  $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }

echo "=== PIPELINE TEST SEQUENCE ($SKILL) ==="

# 1. Direct Wasmtime run with valid input -> the name round-trips into the greeting.
if wasmtime run "$WASM" "Antigravity Verification" 2>&1 | grep -q "Hello, Antigravity Verification!"; then
    pass "[1/4] direct wasmtime (valid input)"
else
    fail "[1/4] direct wasmtime (valid input)"
fi

# 2. Python bridge with valid input -> success message.
if python3 "$SKILL_DIR/run_skill.py" "Unattended Run Mode" 2>&1 | grep -q "Success"; then
    pass "[2/4] python bridge (valid input)"
else
    fail "[2/4] python bridge (valid input)"
fi

# 3. Security (negative): path-traversal payload MUST be rejected (non-zero exit).
if python3 "$SKILL_DIR/run_skill.py" "../../etc/passwd" >/dev/null 2>&1; then
    fail "[3/4] security: reject '../../etc/passwd'"
else
    pass "[3/4] security: reject '../../etc/passwd'"
fi

# 4. Security (positive): a valid multiword name MUST round-trip into the greeting.
if python3 "$SKILL_DIR/run_skill.py" "Ada Lovelace" 2>&1 | grep -q "Hello, Ada Lovelace!"; then
    pass "[4/4] security: accept 'Ada Lovelace'"
else
    fail "[4/4] security: accept 'Ada Lovelace'"
fi

echo "---"
echo "RESULT: $PASS passed, $FAIL failed"
if [ "$FAIL" -eq 0 ]; then
    echo "=== PIPELINE VERIFICATION COMPLETE ==="
else
    exit 1
fi
