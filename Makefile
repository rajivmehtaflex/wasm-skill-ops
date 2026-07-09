# wasm-skill-ops — orchestration for isolated WASI skills.
#
# Targets: provision, build, test, run, install-skill, clean
# The freshly-installed rustup/wasmtime binaries live under HOME; put them on PATH
# for every recipe (each recipe line runs in its own shell).

export PATH := $(HOME)/.cargo/bin:$(HOME)/.wasmtime/bin:$(PATH)

SKILL ?= hello-wasi

.PHONY: provision build test run install-skill install-hermes clean help

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  %-15s %s\n", $$1, $$2}'

provision: ## Install rustup + wasm32-wasip1 + wasmtime (idempotent, non-interactive)
	@./tooling/provision.sh

build: ## Compile every skill to wasm32-wasip1/release
	@for d in skills/*/; do \
	  [ -f "$$d/Cargo.toml" ] || continue; \
	  echo "==> building $$d"; \
	  (cd "$$d" && cargo build --target wasm32-wasip1 --release); \
	done

test: ## Run the validation suite for every skill
	@for d in skills/*/; do \
	  [ -f "$$d/Cargo.toml" ] || continue; \
	  ./tooling/validate.sh "$$(basename "$$d")"; \
	done

run: ## Run a skill's bridge: make run SKILL=hello-wasi NAME=Ada
	@python3 skills/$(SKILL)/run_skill.py "$(NAME)"

install-skill: ## Symlink a skill into /content/.claude/skills so Claude Code loads it
	@mkdir -p /content/.claude/skills
	@ln -sfn $(CURDIR)/skills/$(SKILL) /content/.claude/skills/$(SKILL)
	@echo "Installed: /content/.claude/skills/$(SKILL) -> skills/$(SKILL)"

install-hermes: ## Symlink a skill into ~/.hermes/skills/wasm so Hermes Agent loads it
	@mkdir -p $(HOME)/.hermes/skills/wasm
	@ln -sfn $(CURDIR)/skills/$(SKILL) $(HOME)/.hermes/skills/wasm/$(SKILL)
	@echo "Installed (Hermes): $(HOME)/.hermes/skills/wasm/$(SKILL) -> skills/$(SKILL)"
	@echo "Run 'hermes skills list' to confirm it is discovered."

clean: ## cargo clean in every skill
	@for d in skills/*/; do [ -f "$$d/Cargo.toml" ] && (cd "$$d" && cargo clean) || true; done
