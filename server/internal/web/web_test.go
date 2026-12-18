package web

import (
	"os"
	"path/filepath"
	"testing"
)

func TestFSFromDir(t *testing.T) {
	dir := t.TempDir()
	if _, err := FS(dir); err == nil {
		t.Fatal("expected an error for a directory without index.html")
	}

	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte("INDEX"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := FS(dir); err != nil {
		t.Fatalf("FS(%q) = %v, want nil", dir, err)
	}
}
