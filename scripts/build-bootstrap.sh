#!/usr/bin/env bash
# Inline every "#@include <path>" line of deploy/bootstrap.sh so the result
# is one file that can be pasted or copied onto a host with no checkout.
set -euo pipefail

src=${1:-deploy/bootstrap.sh}
out=${2:-dist/bootstrap.sh}

mkdir -p "$(dirname "$out")"
awk '
	/^#@include / {
		path = $2
		while ((getline line < path) > 0) print line
		if (close(path) != 0) { print "missing include: " path > "/dev/stderr"; exit 1 }
		next
	}
	{ print }
' "$src" >"$out"
chmod 0755 "$out"
echo "wrote $out"
