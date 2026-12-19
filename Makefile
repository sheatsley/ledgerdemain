# Shortcuts for common tasks. Run `make help` to list them.
.PHONY: help build run test clean release

# The code signing certificate in the keychain (docs/signing.md); - for ad hoc
SIGN_IDENTITY ?= Ledgerdemain Self-Signed
export SIGN_IDENTITY

help: ## List available targets
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

build: ## Build build/Ledgerdemain.app
	@scripts/build.sh

run: build ## Build, quit any running copy, and launch
	@pkill -x ledgerdemain || true
	@open build/Ledgerdemain.app

test: ## Run the unit tests
	@scripts/test.sh

clean: ## Remove build products
	@rm -rf .build build

release: ## Publish a release: make release VERSION=X.Y.Z
	@test -n "$(VERSION)" || (echo "usage: make release VERSION=X.Y.Z" && exit 1)
	@scripts/release.sh $(VERSION)
