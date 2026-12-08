.PHONY: build build-client build-server package deploy dev check check-client check-server clean help

# ──────────────────────────────────────────────
# Build
# ──────────────────────────────────────────────

build: build-client build-server ## Build both client and server

build-client: ## Build React production bundle
	cd client && npm run build

# Target architecture for the deployed binary; override for ARM hosts,
# e.g. `make deploy GOARCH=arm64` for Graviton or the Pi 5.
GOARCH ?= amd64

build-server: ## Compile static Linux Go binary for $(GOARCH)
	cd server && CGO_ENABLED=0 GOOS=linux GOARCH=$(GOARCH) go build -o bin/server ./cmd/api

# ──────────────────────────────────────────────
# Package — assemble deploy artifacts
# ──────────────────────────────────────────────

DIST_DIR := dist

package: build ## Build and assemble deploy artifacts into dist/
	rm -rf $(DIST_DIR)
	mkdir -p $(DIST_DIR)/static
	cp server/bin/server $(DIST_DIR)/server
	cp -r client/build/* $(DIST_DIR)/static/
	@echo "Deploy artifacts ready in $(DIST_DIR)/"

# ──────────────────────────────────────────────
# Deploy
# ──────────────────────────────────────────────

deploy: package ## Build, package, and deploy to production
	./scripts/deploy.sh

# ──────────────────────────────────────────────
# Development
# ──────────────────────────────────────────────

dev: ## Start development environment
	docker compose up --build

# ──────────────────────────────────────────────
# Checks (same steps CI runs)
# ──────────────────────────────────────────────

check: check-client check-server ## Run all lint, type, and test checks

check-client: ## Format check, lint, typecheck and test the client
	cd client && npm run format:check && npm run lint && npm run typecheck && npm test

check-server: ## Vet, lint and race-test the server
	cd server && go vet ./... && go test -race ./...
	cd server && if command -v golangci-lint >/dev/null; then golangci-lint run ./...; \
		else docker run --rm -v "$$PWD":/app -w /app golangci/golangci-lint:v2.15.0 golangci-lint run ./...; fi

# ──────────────────────────────────────────────
# Cleanup
# ──────────────────────────────────────────────

clean: ## Remove build artifacts
	rm -rf client/build server/bin $(DIST_DIR)

# ──────────────────────────────────────────────
# Help
# ──────────────────────────────────────────────

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}'