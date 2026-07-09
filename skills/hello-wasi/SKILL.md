---
name: hello-wasi
description: Run a greeting through an isolated WASI (WebAssembly) sandbox. Use when you want to demonstrate or test securely-sandboxed execution of agent-supplied input at near-native speed with a strict capability boundary (zero filesystem/environment/network access).
version: 0.1.0
author: wasm-skill-ops
license: MIT
platforms: [linux, macos, windows]
metadata:
  hermes:
    tags: [wasm, wasi, sandbox, security, webassembly, hello-wasi]
    related_skills: [hermes-agent]
---

# Secure Sandboxed Greeting Utility

## Description
Executes a high-isolation WASI sub-process wrapper to safely handle agent-supplied input.
The guest module runs with zero host authority — no filesystem, environment, or network
access — at near-native speed (1–5ms cold start) without exposing the host kernel surface.

## Usage / Prompts
- "Trigger the isolated WASI skill container for Ada"
- "Safely run the hello world WASI tool using input Grace Hopper"

## Execution Mapping
```bash
python3 /content/wasm-skill-ops/skills/hello-wasi/run_skill.py "{name}"
```
