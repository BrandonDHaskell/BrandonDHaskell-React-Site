# Builds the same single binary that production runs: the client bundle is
# embedded into the Go server, so the runtime image holds two files.

# ── Client build ───────────────────────────────────────────────
FROM node:26-slim AS client

WORKDIR /client

# Install from the lockfile first so this layer caches across source edits
COPY client/package.json client/package-lock.json ./
RUN npm ci

COPY client/ ./
RUN npm run build

# ── Server build ───────────────────────────────────────────────
FROM golang:1.27 AS server

WORKDIR /server

COPY server/go.mod ./
RUN go mod download

COPY server/ ./
COPY --from=client /client/build/ ./internal/web/dist/
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/server ./cmd/api
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/healthcheck ./cmd/healthcheck

# ── Runtime ────────────────────────────────────────────────────
# Distroless contains no shell, no package manager, no libc:
# only the binaries and TLS root certificates.
FROM gcr.io/distroless/static-debian12

COPY --from=server /out/server /server
COPY --from=server /out/healthcheck /healthcheck

EXPOSE 4000

CMD ["/server"]
