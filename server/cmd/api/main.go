// Command api serves the React build and the JSON API.
package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"BrandonDHaskell-React-Site/server/internal/config"
	"BrandonDHaskell-React-Site/server/internal/handlers"
	"BrandonDHaskell-React-Site/server/internal/middleware"
	"BrandonDHaskell-React-Site/server/internal/web"
)

func main() {
	// run owns every deferred cleanup, so they all complete before we exit
	if err := run(); err != nil {
		log.Fatal(err)
	}
	log.Println("server stopped gracefully")
}

func run() error {
	cfg := config.Load()

	static, err := web.FS(cfg.StaticDir)
	if err != nil {
		return err
	}

	// Rate limiter for API routes: 20 requests per minute per IP.
	// Static assets are excluded since browsers/Cloudflare cache them.
	apiLimiter := middleware.NewRateLimiter(20, 1*time.Minute)
	defer apiLimiter.Stop()

	mux := http.NewServeMux()

	// Health & diagnostic endpoints (not rate-limited, used by monitoring)
	mux.HandleFunc("/healthz", handlers.HealthHandler)

	// Mount API under /api (rate-limited)
	mux.Handle("/api/hello", apiLimiter.Limit(http.HandlerFunc(handlers.HelloHandler)))

	// Serve React static build with SPA fallback
	mux.Handle("/", handlers.SPAHandler(static))

	// Apply middleware: Logger → SecureHeaders → CORS → mux
	handler := middleware.Logger(middleware.SecureHeaders(middleware.CORS(cfg.CORSOrigins)(mux)))

	srv := &http.Server{
		Addr:         net.JoinHostPort(cfg.BindAddr, cfg.Port),
		Handler:      handler,
		ReadTimeout:  5 * time.Second,
		WriteTimeout: 10 * time.Second,
		IdleTimeout:  60 * time.Second,
	}

	// Listen for SIGINT (Ctrl+C) and SIGTERM (systemctl stop/restart).
	// When received, the context cancels and we begin graceful shutdown.
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	// Serve in a goroutine so this one can wait for either a signal or a
	// listener failure (port in use, for example).
	serveErr := make(chan error, 1)
	go func() {
		source := cfg.StaticDir
		if source == "" {
			source = "embedded"
		}
		log.Printf("env=%s | listening on %s | static=%s", cfg.Env, srv.Addr, source)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			serveErr <- err
		}
		close(serveErr)
	}()

	select {
	case err, failed := <-serveErr:
		if failed {
			return fmt.Errorf("server error: %w", err)
		}
		return nil
	case <-ctx.Done():
		log.Println("shutdown signal received, draining connections...")
	}

	// Give in-flight requests a deadline to complete before forcing a stop.
	// Keep this under systemd's TimeoutStopSec and Compose's
	// stop_grace_period (both 20s).
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()

	if err := srv.Shutdown(shutdownCtx); err != nil {
		return fmt.Errorf("forced shutdown: %w", err)
	}
	return nil
}
