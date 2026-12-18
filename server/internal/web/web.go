// Package web embeds the client build so the server ships as one binary.
//
// `make build-server` copies client/build into dist/ before compiling. A
// plain `go build` without that step still compiles (dist/ holds only
// .gitkeep), and FS then reports the missing index.html at startup.
package web

import (
	"embed"
	"errors"
	"fmt"
	"io/fs"
	"os"
)

//go:embed all:dist
var dist embed.FS

// FS returns the static root: dir on disk when set (handy while iterating on
// the client), otherwise the embedded build. It fails if index.html is
// missing so a binary built without the client never starts.
func FS(dir string) (fs.FS, error) {
	var root fs.FS
	if dir != "" {
		root = os.DirFS(dir)
	} else {
		sub, err := fs.Sub(dist, "dist")
		if err != nil {
			return nil, fmt.Errorf("opening embedded build: %w", err)
		}
		root = sub
	}

	if _, err := fs.Stat(root, "index.html"); err != nil {
		if errors.Is(err, fs.ErrNotExist) {
			return nil, errors.New("index.html not found: run `make build-server`, or set STATIC_DIR to a client build")
		}
		return nil, fmt.Errorf("checking index.html: %w", err)
	}
	return root, nil
}
