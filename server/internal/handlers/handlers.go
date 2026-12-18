// Package handlers holds the HTTP handlers for the API and the SPA file server.
package handlers

import (
	"encoding/json"
	"io/fs"
	"log/slog"
	"net/http"
	"path"
	"strings"
)

// HealthHandler reports liveness for the deploy script, uptime check and Docker health checks.
func HealthHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	writeJSON(w, map[string]string{
		"status": "ok",
	})
}

// HelloHandler is a placeholder API endpoint.
func HelloHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	writeJSON(w, map[string]string{
		"message": "Hello from Go backend",
	})
}

// SPAHandler serves files from root and falls back to index.html for any
// path that is not a regular file, so React's client-side router can handle
// it. Directories never get a listing, and dotfiles (such as dist/.gitkeep)
// are treated as missing.
//
// http.FileServerFS and http.ServeFileFS reject any ".." in the request
// path with 400, and fs.FS cannot open names outside root, so traversal
// such as GET /../../etc/passwd cannot escape.
func SPAHandler(root fs.FS) http.Handler {
	files := http.FileServerFS(root)

	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		name := strings.TrimPrefix(path.Clean(r.URL.Path), "/")

		if !isServable(root, name) {
			// The HTML must be revalidated so a deploy is picked up at once;
			// it is what points at the new hashed assets.
			w.Header().Set("Cache-Control", "no-cache")
			http.ServeFileFS(w, r, root, "index.html")
			return
		}

		// Vite content-hashes every file under assets/, so a URL there
		// never changes meaning and can be cached for good.
		if strings.HasPrefix(name, "assets/") {
			w.Header().Set("Cache-Control", "public, max-age=31536000, immutable")
		}
		files.ServeHTTP(w, r)
	})
}

// isServable reports whether name is a regular, non-hidden file in root.
func isServable(root fs.FS, name string) bool {
	if name == "" || name == "index.html" {
		return false
	}
	for segment := range strings.SplitSeq(name, "/") {
		if strings.HasPrefix(segment, ".") {
			return false
		}
	}
	info, err := fs.Stat(root, name)
	return err == nil && info.Mode().IsRegular()
}

// writeJSON encodes v as the response body. Headers are already sent by the
// time encoding fails, so the error can only be logged.
func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	if err := json.NewEncoder(w).Encode(v); err != nil {
		slog.Error("writing JSON response", "err", err)
	}
}
