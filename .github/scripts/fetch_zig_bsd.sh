#!/bin/bash

# Download the x86_64 Zig compiler for a BSD VM into zig-dl/, checked against the sha256 in
# ziglang.org's download index. install_zig.sh installs it inside the VM.
# Usage: fetch_zig_bsd.sh freebsd|openbsd|netbsd

set -euo pipefail

os=$1
version=$(sed -n 's/.*minimum_zig_version = "\(.*\)".*/\1/p' build.zig.zon)
zig=zig-x86_64-$os-$version
file=zig-dl/$zig.tar.xz

curl() {
  command curl -fsSL --retry 5 --retry-delay 30 --retry-all-errors "$@"
}

sum=$(curl https://ziglang.org/download/index.json |
  jq -er --arg v "$version" --arg t "x86_64-$os" '.[$v][$t].shasum')
mkdir -p zig-dl
curl -o "$file" "https://ziglang.org/download/$version/$zig.tar.xz"
actual=$(sha256sum "$file" | cut -d ' ' -f 1)
if [[ $actual != "$sum" ]]; then
  echo "$file: sha256 $actual, expected $sum" >&2
  rm "$file"
  exit 1
fi
