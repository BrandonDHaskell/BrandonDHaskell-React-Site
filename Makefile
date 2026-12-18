.PHONY: build build-client build-server release bootstrap dev check check-client check-server clean help

# ──────────────────────────────────────────────
# Build
# ──────────────────────────────────────────────

build: build-server ## Build the server binary with the client embedded

build-client: ## Build React production bundle
	cd client && npm run build

# Lightsail plans are x86_64; override for ARM hosts,
# e.g. `make build GOARCH=arm64` for Graviton or the Pi 5.
GOARCH ?= amd64
EMBED_DIR := server/internal/web/dist

build-server: build-client ## Compile a static Linux binary for $(GOARCH) with the client embedded
	find $(EMBED_DIR) -mindepth 1 ! -name .gitkeep -delete
	cp -r client/build/. $(EMBED_DIR)/
	cd server && CGO_ENABLED=0 GOOS=linux GOARCH=$(GOARCH) \
		go build -trimpath -ldflags="-s -w" -o bin/server ./cmd/api

# ──────────────────────────────────────────────
# Release: the single artifact the deploy workflow ships
# ──────────────────────────────────────────────

DIST_DIR := dist

release: build-server ## Write dist/server-$(GOARCH) and its SHA-256 checksum
	mkdir -p $(DIST_DIR)
	cp server/bin/server $(DIST_DIR)/server-$(GOARCH)
	cd $(DIST_DIR) && sha256sum server-$(GOARCH) > server-$(GOARCH).sha256
	@echo "Release artifact ready: $(DIST_DIR)/server-$(GOARCH)"

bootstrap: ## Write dist/bootstrap.sh, the self-contained server setup script
	./scripts/build-bootstrap.sh deploy/bootstrap.sh $(DIST_DIR)/bootstrap.sh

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
	find $(EMBED_DIR) -mindepth 1 ! -name .gitkeep -delete

# ──────────────────────────────────────────────
# Help
# ──────────────────────────────────────────────

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}'