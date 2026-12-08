package handlers

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// newStaticTree builds a static root holding index.html and one asset, plus
// a secret file beside (not inside) the root for traversal tests.
func newStaticTree(t *testing.T) string {
	t.Helper()
	base := t.TempDir()
	root := filepath.Join(base, "static")
	mustWrite(t, filepath.Join(root, "index.html"), "INDEX")
	mustWrite(t, filepath.Join(root, "assets", "app.js"), "APP")
	mustWrite(t, filepath.Join(base, "secret.txt"), "SECRET")
	return root
}

func mustWrite(t *testing.T, path, body string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestSPAHandler(t *testing.T) {
	h := SPAHandler(newStaticTree(t))

	tests := []struct {
		name     string
		path     string
		wantCode int
		wantBody string
	}{
		{"existing asset", "/assets/app.js", http.StatusOK, "APP"},
		{"root serves index", "/", http.StatusOK, "INDEX"},
		{"client route falls back to index", "/projects/portunus", http.StatusOK, "INDEX"},
		// http.ServeFile rejects any ".." in the raw path with 400
		{"dot-dot cannot escape root", "/../secret.txt", http.StatusBadRequest, ""},
		{"encoded dot-dot cannot escape root", "/%2e%2e/secret.txt", http.StatusBadRequest, ""},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, tt.path, nil))

			if rec.Code != tt.wantCode {
				t.Fatalf("status = %d, want %d", rec.Code, tt.wantCode)
			}
			body := rec.Body.String()
			if strings.Contains(body, "SECRET") {
				t.Fatalf("served a file outside the static root")
			}
			if !strings.Contains(body, tt.wantBody) {
				t.Fatalf("body = %q, want it to contain %q", body, tt.wantBody)
			}
		})
	}
}

func TestHealthHandler(t *testing.T) {
	tests := []struct {
		method   string
		wantCode int
	}{
		{http.MethodGet, http.StatusOK},
		{http.MethodPost, http.StatusMethodNotAllowed},
	}
	for _, tt := range tests {
		t.Run(tt.method, func(t *testing.T) {
			rec := httptest.NewRecorder()
			HealthHandler(rec, httptest.NewRequest(tt.method, "/healthz", nil))
			if rec.Code != tt.wantCode {
				t.Fatalf("status = %d, want %d", rec.Code, tt.wantCode)
			}
		})
	}
}
