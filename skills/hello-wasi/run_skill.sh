#!/usr/bin/env sh
set -eu

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
WASM_PATH="$HERE/target/wasm32-wasip1/release/hello-wasi.wasm"
NAME="${1:-Hermes-Autonomous-Core}"

if [ ! -f "$WASM_PATH" ]; then
  printf '%s\n' "[CRITICAL ERROR] Compiled WASI binary missing at $WASM_PATH" >&2
  exit 1
fi

if ! printf '%s\n' "$NAME" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9 _.-]{0,63}$'; then
  printf '%s\n' '[Access Denied] Input rejected by bridge allowlist.' >&2
  exit 1
fi

exec timeout 2s wasmtime run "$WASM_PATH" "$NAME"
