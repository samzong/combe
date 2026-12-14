CARGO := cargo

BOLD  := \033[1m
CYAN  := \033[36m
GREEN := \033[32m
RESET := \033[0m

.DEFAULT_GOAL := help

# ── Build ────────────────────────────────────────────────────────────────────

.PHONY: build release

GHOSTTY := vendor/ghostty/build.zig

$(GHOSTTY):
	git submodule update --init -- vendor/ghostty
	@want=$$(sed -n 's/.*minimum_zig_version = "\([^"]*\)".*/\1/p' vendor/ghostty/build.zig.zon); \
	if [ -z "$$want" ]; then echo 'error: minimum_zig_version missing from vendor/ghostty/build.zig.zon'; exit 1; fi; \
	if ! command -v zig >/dev/null 2>&1; then \
		if command -v brew >/dev/null 2>&1; then printf 'zig %s not found; brew install zig\n' "$$want"; brew install zig; \
		else printf 'error: zig %s is required\n' "$$want"; exit 1; fi; \
	fi; \
	have=$$(zig version); \
	if ! awk -v w="$$want" -v h="$$have" 'BEGIN { sub(/[-+].*/, "", w); sub(/[-+].*/, "", h); nw = split(w, a, "."); nh = split(h, b, "."); if (nw != 3 || nh != 3) exit 1; for (i = 1; i <= 3; i++) if (a[i] !~ /^[0-9]+$$/ || b[i] !~ /^[0-9]+$$/) exit 1; exit !(b[1] + 0 == a[1] + 0 && b[2] + 0 == a[2] + 0 && b[3] + 0 >= a[3] + 0) }'; then \
		printf 'error: vendor/ghostty needs zig >=%s (<same minor), found %s\n' "$$want" "$$have"; exit 1; \
	fi

build: $(GHOSTTY) ## Debug build
	$(CARGO) build -p combe

release: $(GHOSTTY) ## Release build
	$(CARGO) build --release -p combe

# ── Quality ──────────────────────────────────────────────────────────────────

.PHONY: check audit test lint fmt

check: $(GHOSTTY) audit ## Full quality gate — dependency audit, format, lint, test
	@printf '\n$(BOLD)[2/4] Checking format$(RESET)\n'
	$(CARGO) fmt --all -- --check
	@printf '\n$(BOLD)[3/4] Running clippy$(RESET)\n'
	$(CARGO) clippy --workspace --all-targets -- -D warnings
	@printf '\n$(BOLD)[4/4] Running tests$(RESET)\n'
	$(CARGO) test --workspace
	@printf '\n$(GREEN)  ✓ All checks passed$(RESET)\n\n'

audit: ## Check locked Rust dependencies for known vulnerabilities
	@printf '\n$(BOLD)[1/4] Auditing dependencies$(RESET)\n'
	$(CARGO) audit --file Cargo.lock

test: $(GHOSTTY) ## Run workspace tests
	$(CARGO) test --workspace

lint: $(GHOSTTY) ## Run clippy
	$(CARGO) clippy --workspace --all-targets -- -D warnings

fmt: ## Format code
	$(CARGO) fmt --all

# ── App ──────────────────────────────────────────────────────────────────────

APP := /Applications/Combe.app
APP_BIN := $(APP)/Contents/MacOS/Combe
BINDIR ?= $(shell \
	if [ -w /opt/homebrew/bin ]; then echo /opt/homebrew/bin; \
	elif [ -w /usr/local/bin ]; then echo /usr/local/bin; \
	else echo $(HOME)/.local/bin; fi)

.PHONY: app run install uninstall

run: app ## Build and run build/Combe.app in the foreground
	build/Combe.app/Contents/MacOS/Combe

app: $(GHOSTTY) ## Build build/Combe.app
	bash scripts/package_app.sh

install: app ## Install Combe.app and link combe onto PATH
	rm -rf $(APP)
	cp -R build/Combe.app $(APP)
	-/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f $(APP) >/dev/null 2>&1
	mkdir -p $(BINDIR)
	ln -sf $(APP_BIN) $(BINDIR)/combe
	@echo $(APP)
	@echo $(BINDIR)/combe

uninstall: ## Remove Combe.app and the combe symlink
	rm -rf $(APP)
	@if [ -L "$(BINDIR)/combe" ]; then \
		target=$$(readlink "$(BINDIR)/combe"); \
		if [ "$$target" = "$(APP_BIN)" ]; then rm -f "$(BINDIR)/combe"; fi; \
	fi
	@echo removed $(APP)

# ── Release ──────────────────────────────────────────────────────────────────

.PHONY: release-ready release-patch release-minor release-major

release-ready:
	@command -v cargo-release >/dev/null || { echo 'error: cargo-release is required (cargo install cargo-release)'; exit 1; }
	@git diff --quiet && git diff --cached --quiet || { echo 'error: commit or stash changes before release'; exit 1; }

release-patch: release-ready ## Bump patch + commit + tag + push (append EXECUTE=1 to apply)
	cargo release patch $(if $(EXECUTE),--execute,)

release-minor: release-ready ## Bump minor + commit + tag + push (append EXECUTE=1 to apply)
	cargo release minor $(if $(EXECUTE),--execute,)

release-major: release-ready ## Bump major + commit + tag + push (append EXECUTE=1 to apply)
	cargo release major $(if $(EXECUTE),--execute,)

# ── Maintenance ──────────────────────────────────────────────────────────────

.PHONY: clean

clean: ## Remove build artifacts
	$(CARGO) clean

# ── Help ─────────────────────────────────────────────────────────────────────

.PHONY: help

help: ## Show available targets
	@awk 'BEGIN {FS = ":.*## "; printf "\n$(BOLD)Combe$(RESET) — worktree-aware terminal\n"} \
		/^# ── / {n = $$0; gsub(/(^# ── | (─)+$$)/, "", n); printf "\n$(BOLD)%s$(RESET)\n", n} \
		/^[a-zA-Z_-]+:.*## / {printf "  $(CYAN)make %-12s$(RESET) %s\n", $$1, $$2} \
		END {printf "\n"}' $(MAKEFILE_LIST)
