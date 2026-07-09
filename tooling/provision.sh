#!/usr/bin/env bash
# Idempotent, non-interactive provisioning for the WASI skill-ops toolchain.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

# Use sudo only when not already root (this container runs as root).
if [ "$(id -u)" -eq 0 ]; then SUDO=""; else SUDO="sudo -E"; fi

echo "[INFO] Ensuring system dependencies..."
$SUDO apt-get update -y
$SUDO apt-get install -y \
    curl \
    git \
    build-essential \
    pkg-config \
    libssl-dev \
    python3 \
    python3-pip \
    python3-venv

echo "[INFO] Installing Rust toolchain (rustup)..."
if ! command -v cargo >/dev/null 2>&1; then
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
fi
# shellcheck disable=SC1091
source "$HOME/.cargo/env" || true
export PATH="$HOME/.cargo/bin:$PATH"

echo "[INFO] Adding wasm32-wasip1 target..."
rustup target add wasm32-wasip1

echo "[INFO] Installing Wasmtime..."
if ! command -v wasmtime >/dev/null 2>&1; then
    curl https://wasmtime.dev/install.sh -sSf | bash
fi
export WASMTIME_HOME="$HOME/.wasmtime"
export PATH="$WASMTIME_HOME/bin:$PATH"

echo "[INFO] Installed versions:"
cargo --version
rustc --version
rustup target list --installed | grep wasm || true
wasmtime --version

echo "[INFO] Done. (PATH is exported by the Makefile for build/test.)"
