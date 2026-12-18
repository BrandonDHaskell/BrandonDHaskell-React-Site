// Package config loads server settings from environment variables.
package config

import (
	"log"
	"os"
	"path/filepath"
	"strings"
)

// Config is the server's runtime configuration.
type Config struct {
	// BindAddr defaults to loopback: in production only cloudflared on the
	// same host may reach the server. Containers set it to 0.0.0.0.
	BindAddr string
	Port     string
	Env      string

	// StaticDir overrides the embedded client build when set.
	StaticDir string

	// Comma-separated list of allowed CORS origins.
	// Defaults to the production domain; set CORS_ORIGINS="*" only for local dev.
	CORSOrigins []string

	// Reserved for upcoming features; unused today
	DatabaseURL   string
	SessionSecret string
}

// Load reads Config from the environment, exiting if STATIC_DIR is set but
// unusable.
func Load() Config {
	cfg := Config{
		BindAddr:      envOrDefault("BIND_ADDR", "127.0.0.1"),
		Port:          envOrDefault("PORT", "4000"),
		Env:           envOrDefault("GO_ENV", "development"),
		StaticDir:     os.Getenv("STATIC_DIR"),
		CORSOrigins:   parseOrigins(envOrDefault("CORS_ORIGINS", "https://brandondhaskell.com,https://www.brandondhaskell.com")),
		DatabaseURL:   os.Getenv("DATABASE_URL"),
		SessionSecret: os.Getenv("SESSION_SECRET"),
	}

	if cfg.StaticDir == "" {
		return cfg
	}

	abs, err := filepath.Abs(cfg.StaticDir)
	if err != nil {
		log.Fatalf("invalid STATIC_DIR path: %v", err)
	}
	if info, err := os.Stat(abs); err != nil || !info.IsDir() {
		log.Fatalf("STATIC_DIR does not exist or is not a directory: %s", abs)
	}
	cfg.StaticDir = abs

	return cfg
}

// IsDevelopment reports whether GO_ENV is "development".
func (c Config) IsDevelopment() bool {
	return c.Env == "development"
}

func envOrDefault(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

// parseOrigins splits a comma-separated origin string into a trimmed slice.
// Example: "https://example.com, https://www.example.com" → ["https://example.com", "https://www.example.com"]
func parseOrigins(raw string) []string {
	parts := strings.Split(raw, ",")
	origins := make([]string, 0, len(parts))
	for _, p := range parts {
		if trimmed := strings.TrimSpace(p); trimmed != "" {
			origins = append(origins, trimmed)
		}
	}
	return origins
}
