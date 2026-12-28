#!/bin/bash

# Fetch every Zig package the build uses into zig-pkg/, retrying while a package host is down.
# `zig build --help` runs the build script, which fetches the lazy packages too.

set -euo pipefail

for wait in 30 60 120 0; do
  if zig build --help > /dev/null; then
    exit 0
  fi
  ((wait)) || break
  echo "Fetching the Zig packages failed; retrying in ${wait}s." >&2
  sleep "$wait"
done
exit 1
