# BrandonDHaskell.com: Personal Portfolio Site

A personal portfolio website built from scratch with a React + TypeScript frontend and a Go backend. The site is a single-page application embedded in one Go binary, served from an AWS Lightsail instance that is reachable only through a Cloudflare Tunnel.

**Live site:** [https://brandondhaskell.com](https://brandondhaskell.com)

---

## Overview

This repository is both a portfolio site and a working deployment project. It is structured to show:

- a React + TypeScript frontend built with Vite, with strict type checking, linting and tests
- a Go server that serves static assets and provides SPA fallback routing
- a local Docker Compose environment that runs the same single-binary artifact as production
- continuous deployment: every push to `main` that passes CI is built, shipped through a Cloudflare Tunnel, health-checked, and rolled back automatically if unhealthy

---

## Architecture

```text
                  ┌────────────┐
  visitor ──────▶ │ Cloudflare │  (public TLS, CDN, edge cache)
                  └─────▲──────┘
                        │ outbound tunnel (no inbound ports open)
                  ┌─────┴──────┐
                  │ cloudflared│  (Lightsail, IPv6-only, $3.50/month)
                  └─────┬──────┘
                        │ 127.0.0.1:4000
                  ┌─────▼──────┐
                  │ Go Server  │  (API + embedded React build)
                  └────────────┘
```

Cloudflare terminates TLS and forwards requests down a tunnel that `cloudflared` opens from the instance, so the server needs no public IPv4 address, no open ports, no nginx and no origin certificate. The Go server serves the embedded React build and falls back to `index.html` for client-side routes. See [docs/deployment.md](docs/deployment.md) for the full setup.

---

## Tech Stack

| Layer | Technology |
|---|---|
| Frontend | React 19, TypeScript, Tailwind CSS 4, Vite |
| Backend | Go, `net/http` |
| Build Tooling | Vite, @tailwindcss/vite, ESLint, Prettier, Vitest |
| Local Dev Topology | Docker, Docker Compose |
| Production Infrastructure | AWS Lightsail (Debian, IPv6-only), Cloudflare Tunnel and Access, systemd |
| CI/CD | GitHub Actions (lint, test, build, smoke test, continuous deploy, uptime check), Dependabot |
| Deployment | Versioned releases, atomic symlink switch, health check with automatic rollback |

---

## Key Technical Highlights

- Vite build with a type-check gate, embedded into the Go binary with `go:embed`; content-hashed `/assets/` are served as immutable
- React component architecture backed by TypeScript interfaces
- Accessible modal behavior using custom `useEscapeKey` and `useFocusTrap` hooks
- Dark mode implemented with React context, class-based Tailwind toggling, and `localStorage` persistence
- Image preloading helpers used to reduce visible asset pop-in before animated content is shown
- Go SPA handler over an `fs.FS` that serves static assets directly and falls back to `index.html` for client-side routing
- Local Docker Compose flow that runs the exact production artifact
- Content-Security-Policy and baseline security headers set by Go middleware
- CI that lints, type-checks and tests both halves, builds the Go server for amd64 and arm64, shellchecks the deploy scripts, and smoke-tests the container
- Continuous deployment through Cloudflare Access with no open inbound ports, checksum-verified releases, SQLite backups before each switch, and automatic rollback
- Hardened systemd sandbox, automatic security updates, and a single idempotent bootstrap script for rebuilding the server

---

## Project Structure

```text
├── client/
│   ├── public/                  # Copied as-is to the build root (favicon, robots, sitemap)
│   ├── src/
│   │   ├── components/          # React UI components, theme provider, and tests
│   │   ├── data/                # Structured project data used by the UI
│   │   ├── hooks/               # Custom accessibility and interaction hooks
│   │   ├── images/              # Image assets bundled into the client build
│   │   ├── utils/               # Shared browser-side utility helpers
│   │   ├── index.css            # Tailwind import, theme, and global styles
│   │   └── index.tsx            # React entrypoint
│   ├── index.html               # HTML entry and metadata (Vite entry point)
│   ├── vite.config.ts           # Vite, Tailwind, and Vitest configuration
│   ├── eslint.config.js
│   ├── package.json
│   ├── tsconfig.json            # App type-check settings
│   └── tsconfig.node.json       # Type-check settings for config files
├── server/
│   ├── cmd/
│   │   ├── api/                 # Go server entrypoint
│   │   └── healthcheck/         # Container health probe (distroless has no curl)
│   ├── internal/
│   │   ├── config/              # Environment/config loading
│   │   ├── handlers/            # HTTP handlers and SPA file serving
│   │   ├── middleware/          # Logging, security headers, CORS, rate limiting
│   │   └── web/                 # go:embed of the client build
│   └── go.mod
├── deploy/
│   ├── bootstrap.sh             # Server setup template (built by `make bootstrap`)
│   ├── site-activate            # Install, switch, health-check, roll back a release
│   ├── site.service             # Hardened systemd unit for the Go server
│   ├── cloudflared.service      # Cloudflare Tunnel connector unit
│   └── site.env.example         # Production configuration template
├── docker/
│   └── server.Dockerfile        # Builds client and server into one distroless image
├── docs/
│   └── deployment.md            # Production setup, cutover, and operations
├── scripts/
│   ├── build-bootstrap.sh       # Inlines deploy/ files into dist/bootstrap.sh
│   └── shutdown-dev.sh
├── .github/
│   ├── workflows/ci.yml         # Lint, test, build, and smoke test on every PR
│   ├── workflows/deploy.yml     # Deploy main after CI passes; manual rollback
│   ├── workflows/uptime.yml     # Probe the live site every 30 minutes
│   └── dependabot.yml
├── docker-compose.yml           # Runs the production image locally
├── Makefile                     # Build, release, bootstrap, and check commands
└── README.md
```

---

## Frontend Notes

The frontend is implemented as a React single-page application with TypeScript and Tailwind CSS.

Notable implementation details:

- `ThemeContext.tsx` manages light/dark mode and persists the selected theme in `localStorage`
- `useEscapeKey.ts` closes the project detail dialog when Escape is pressed
- `useFocusTrap.ts` keeps keyboard focus inside the modal while it is open and restores prior focus on close
- `imagePreload.ts` preloads project and profile images before they are revealed in the UI
- `projects.ts` separates project content from presentation components

---

## Backend Notes

The Go server currently provides:

- `GET /healthz` for health checks
- `GET /api/hello` as a simple API endpoint
- static file serving from the embedded client build (or `STATIC_DIR` when set)
- SPA fallback routing so client-side paths resolve to `index.html`

The server is built with the Go standard library and configures `ReadTimeout`, `WriteTimeout`, and `IdleTimeout` on the HTTP server.

---

## Accessibility

This project includes accessibility-focused implementation details in the frontend:

- skip navigation link for keyboard and screen-reader users
- semantic sections for profile, projects, and contact content
- `aria-label` usage on icon-only controls and modal close actions
- keyboard-accessible modal dismissal with Escape
- focus trapping inside the modal while it is open
- preserved focus return when the modal closes

These behaviors are implemented directly in the React code rather than being delegated to a UI component library.

---

## Security and Operations

Production configuration includes the following operational and security-related decisions:

- the instance has no public IPv4 address and no open inbound ports; all traffic arrives through an outbound Cloudflare Tunnel
- the Go server listens on loopback only, so `CF-Connecting-IP` can be trusted for per-visitor rate limiting
- deploys authenticate with a Cloudflare Access service token plus an SSH key whose user may run a single root command
- releases are checksum-verified, switched atomically, and rolled back automatically if `/healthz` fails
- the server runs as an unprivileged user inside a systemd sandbox with memory limits
- the Go server sets a Content-Security-Policy and HTTP read, write, and idle timeouts

---

## Getting Started

### Prerequisites

- Docker and Docker Compose for the local multi-container environment
- Node.js and npm for frontend-only local development
- A Go toolchain compatible with the version declared in `server/go.mod` for backend-only local development

---

### Local Development with Docker Compose

```bash
make dev
```

This builds the production image (client bundle embedded in the Go binary, on a distroless base) and serves it at `http://localhost:8080`.

---

### Frontend-Only Development

For fast client iteration with hot module replacement, use the Vite dev server.

```bash
cd client
npm install
npm run dev
```

That serves the app on port `3000`. Other client scripts: `npm run lint`, `npm run typecheck`, `npm test`, `npm run format`.

---

### Backend-Only Development

```bash
cd server
go run ./cmd/api
```

The server serves the embedded client build, so run `make build-server` once first, or point it at a client build on disk:

```bash
STATIC_DIR=../client/build go run ./cmd/api
```

---

## Environment Variables

The server reads configuration from environment variables in `server/internal/config/config.go`.

| Variable | Default | Purpose |
|---|---|---|
| `BIND_ADDR` | `127.0.0.1` | Listen address; containers use `0.0.0.0` |
| `PORT` | `4000` | HTTP listen port |
| `GO_ENV` | `development` | Environment label used by the server |
| `STATIC_DIR` | empty | Serve a client build from disk instead of the embedded one |
| `DATABASE_URL` | empty | Reserved for future backend features |
| `SESSION_SECRET` | empty | Reserved for future backend features |
| `CORS_ORIGINS` | apex and `www` origins | Allowed CORS origins, comma-separated |

---

## Checks and CI

```bash
make check
```

Runs the same checks as CI: Prettier, ESLint, `tsc` and Vitest for the client; `go vet`, `go test -race` and `golangci-lint` for the server (using the Docker image if `golangci-lint` is not installed).

`.github/workflows/ci.yml` runs these on every pull request and push to `main`, builds the Go server for both amd64 and arm64, shellchecks the deploy scripts, verifies the systemd units, and then brings up the Docker Compose stack and probes it. Dependabot opens weekly grouped updates for npm, Go modules, GitHub Actions, and Docker base images.

---

## Build and Release

```bash
make build                  # client bundle, then server/bin/server with it embedded
make release                # dist/server-amd64 plus a SHA-256 checksum
make release GOARCH=arm64   # for a Graviton host or the Pi 5
make bootstrap              # dist/bootstrap.sh, the self-contained server setup script
```

---

## Deployment

Every push to `main` that passes CI triggers `.github/workflows/deploy.yml`, which:

1. builds the release binary for the commit
2. uploads it over SSH through Cloudflare Access to `/opt/site/incoming/<sha>/`
3. runs `site-activate <sha>`, which verifies the checksum, backs up SQLite databases, switches the `current` symlink, restarts the service, and rolls back if `/healthz` fails
4. purges the Cloudflare cache and checks the live site

Rolling back is a manual run of the same workflow with an older commit SHA. Setup, cutover from EC2, and day-to-day operations are in [docs/deployment.md](docs/deployment.md).

---

## Design Decisions

**Why Vite?**  
The project originally used a hand-written Webpack config. Vite replaces three config files and a dozen loaders with one short `vite.config.ts`, gives near-instant dev server startup and HMR, and is the build tool the React ecosystem has standardized on. Output lands in `client/build`, which `make build-server` embeds into the Go binary.

**Why Tailwind CSS?**  
Tailwind keeps styling close to the component markup. Version 4 is configured in CSS (`index.css`) and plugs into Vite directly, with class-based dark mode via `@custom-variant`.

**Why custom hooks for modal behavior?**  
The project detail dialog uses `useEscapeKey` and `useFocusTrap` to implement modal keyboard behavior directly in application code. This makes the accessibility behavior visible and reusable without introducing a separate UI framework.

**Why preload images?**  
The profile section and project list rely on image assets as part of the initial presentation. Preloading reduces visible late-loading behavior before the content is shown.

**Why Go for the backend?**  
The current backend needs are modest: serve static files, support a small API surface, and run as a simple deployable service. Go fits that shape well with a compiled binary and a small standard-library HTTP stack.

**Why Docker Compose for local development?**  
Compose builds and runs the same single-binary artifact that production runs, so the smoke test in CI exercises exactly what ships.

**Why a Cloudflare Tunnel on an IPv6-only instance?**  
AWS bills every public IPv4 address, which on a small instance costs as much as the instance itself. Cloudflare already terminates TLS, and a tunnel lets the origin connect outward to it, so the IPv4 address, inbound ports, nginx, and origin certificate all become unnecessary. The whole server costs $3.50/month.

**Why embed the client in the Go binary?**  
A release is one file with one checksum. Deploys and rollbacks become a symlink switch, and there is no window where new HTML points at assets that have not been copied yet.

---

## Roadmap

- [x] Add navigation bar with section anchors
- [ ] Add resume download link
- [ ] Add dedicated skills / technologies section
- [ ] Add experience section highlighting professional background
- [ ] Replace early learning projects with more advanced software projects
- [ ] Expand backend middleware and API surface as server needs grow
- [ ] Add database-backed features when the site requires persisted data
- [x] Improve SEO and social preview metadata
- [x] Add CI/CD automation for build and deployment validation

---

## Repository Goal

This repository is intended to demonstrate practical software engineering decisions across frontend development, backend delivery, deployment, and production-aware application structure.