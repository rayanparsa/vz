PREFIX      ?= /usr/local
BUILD_DIR   := .build
CONFIG      ?= debug
BIN         := $(BUILD_DIR)/$(CONFIG)/vz
ENTITLEMENTS := entitlements.plist

# With only the Command Line Tools (no Xcode), SwiftPM does not find the
# swift-testing macro plugin. Point the compiler at it explicitly.
DEVELOPER_DIR := $(shell xcode-select -p 2>/dev/null)
TESTING_PLUGINS := $(DEVELOPER_DIR)/usr/lib/swift/host/plugins/testing
ifneq ($(wildcard $(TESTING_PLUGINS)),)
TEST_FLAGS := -Xswiftc -plugin-path -Xswiftc $(TESTING_PLUGINS)
endif

.PHONY: all build release sign test test-core install uninstall format lint schema-check schema-doc check clean

all: build

# A build under sudo leaves root-owned files that make every later build fail
# with "Operation not permitted". Say how to fix it instead.
build:
	@if [ "$$(id -u)" != 0 ] && [ -n "$$(find $(BUILD_DIR) -user 0 -print -quit 2>/dev/null)" ]; then \
		echo "error: $(BUILD_DIR) has files owned by root (from a build under sudo)."; \
		echo "Fix it once with: sudo chown -R $$(id -un) $(BUILD_DIR)"; exit 1; fi
	swift build -c $(CONFIG)
	@$(MAKE) --no-print-directory sign CONFIG=$(CONFIG)

release:
	@$(MAKE) --no-print-directory build CONFIG=release

# Virtualization.framework refuses to run without the entitlement.
sign:
	./scripts/sign.sh $(BIN) $(ENTITLEMENTS)

# swift test re-links the debug binary and drops its entitlements: sign again.
test:
	swift test $(TEST_FLAGS)
	@$(MAKE) --no-print-directory sign CONFIG=debug

# Fast tests that do not need macOS 27 or entitlements.
test-core:
	swift test $(TEST_FLAGS) --filter 'LabCoreTests|LabImagesTests|LabOSTests'
	@$(MAKE) --no-print-directory sign CONFIG=debug

# The binary looks for the schema and examples in ../share/vz. zsh and
# bash-completion look for completion scripts in share/zsh/site-functions and
# share/bash-completion/completions.
# install only copies: build with `make release` as yourself first. Building
# under sudo leaves root-owned files in .build that break later builds.
ZSH_COMPLETION  := $(PREFIX)/share/zsh/site-functions/_vz
BASH_COMPLETION := $(PREFIX)/share/bash-completion/completions/vz

install:
	@test -x $(BUILD_DIR)/release/vz || { \
		echo "error: no release build. Run 'make release' (without sudo), then 'sudo make install'."; exit 1; }
	install -d $(PREFIX)/bin $(PREFIX)/share/vz/schema $(PREFIX)/share/vz/examples \
		$(dir $(ZSH_COMPLETION)) $(dir $(BASH_COMPLETION))
	install -m 0755 $(BUILD_DIR)/release/vz $(PREFIX)/bin/vz
	install -m 0644 schema/27.json $(PREFIX)/share/vz/schema/
	cp -R examples/. $(PREFIX)/share/vz/examples/
	$(BUILD_DIR)/release/vz completion zsh > $(ZSH_COMPLETION)
	$(BUILD_DIR)/release/vz completion bash > $(BASH_COMPLETION)
	chmod 0644 $(ZSH_COMPLETION) $(BASH_COMPLETION)

uninstall:
	rm -f $(PREFIX)/bin/vz $(ZSH_COMPLETION) $(BASH_COMPLETION)
	rm -rf $(PREFIX)/share/vz

format:
	swift format --in-place --recursive Sources Tests Package.swift

# --strict: findings fail the target, as they fail CI.
lint:
	swift format lint --strict --recursive Sources Tests Package.swift

# Validates the examples against the schema, and checks that the generated
# schema reference (docs/reference/schema.md) matches the schema.
schema-check:
	./scripts/check-examples.sh
	python3 scripts/schema-doc.py --check

# What CI checks that needs no VM: run before pushing.
check: lint test-core schema-check
	./scripts/check-repo.sh origin/main

# Writes docs/reference/schema.md from schema/27.json. Run it after any schema change.
schema-doc:
	python3 scripts/schema-doc.py

clean:
	rm -rf $(BUILD_DIR)
