.PHONY: help build test app release universal dist dist-universal install-cli run clean

SHELL := /bin/zsh
VERSION := $(shell cat VERSION 2>/dev/null || echo 0.6.0)
DEV_DIR := $(shell xcode-select -p 2>/dev/null)
CLT_TESTING_PLUGIN := /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib

ifeq ($(DEV_DIR),/Library/Developer/CommandLineTools)
  ifneq ($(wildcard $(CLT_TESTING_PLUGIN)),)
    SWIFT_TEST_FLAGS := -Xswiftc -load-plugin-library -Xswiftc $(CLT_TESTING_PLUGIN)
  endif
endif

help: ## Show available targets
	@echo "Switcher v$(VERSION) — Build & Release Targets"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  make %-16s %s\n", $$1, $$2}'

build: ## Build Swift package (debug)
	swift build

test: ## Run all Swift Testing unit suites
	swift test $(SWIFT_TEST_FLAGS)

app: ## Build and bundle local debug Switcher.app
	./scripts/bundle-app.sh debug

release: ## Build and bundle optimized release Switcher.app (host arch)
	./scripts/bundle-app.sh release

universal: ## Build and bundle Universal (arm64 + x86_64) release Switcher.app
	./scripts/bundle-app.sh release --universal

dist: ## Package release ZIP + DMG + SHA256SUMS in dist/ (host arch)
	./scripts/package-release.sh

dist-universal: ## Package Universal (arm64 + x86_64) release ZIP + DMG + SHA256SUMS in dist/
	./scripts/package-release.sh --universal

install-cli: ## Symlink Switcher CLI into ~/.local/bin/switcher
	@mkdir -p "$(HOME)/.local/bin"
	@ln -sf "$(CURDIR)/build/Switcher.app/Contents/MacOS/Switcher" "$(HOME)/.local/bin/switcher"
	@echo "Installed CLI symlink: $(HOME)/.local/bin/switcher"
	@echo "Ensure $(HOME)/.local/bin is in your PATH, then run: switcher doctor"

run: app ## Build debug Switcher.app, restart running instance, and open it
	pkill -x Switcher || true
	open build/Switcher.app

clean: ## Remove build artifacts (.build, build, dist)
	rm -rf .build build dist
