// Command healthcheck exits 0 when the local server's /healthz returns 200.
package main

import (
	"net/http"
	"os"
	"time"
)

// healthcheck is a minimal binary used by Docker's HEALTHCHECK directive.
// Distroless images have no shell, curl, or wget, so this replaces
// the typical "CMD-SHELL curl -f ..." approach.
func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "4000"
	}

	client := &http.Client{Timeout: 2 * time.Second}
	resp, err := client.Get("http://localhost:" + port + "/healthz")
	if err != nil {
		os.Exit(1)
	}
	_ = resp.Body.Close() // the status code is all that matters here
	if resp.StatusCode != http.StatusOK {
		os.Exit(1)
	}
}
