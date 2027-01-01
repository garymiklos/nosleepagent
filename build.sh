#!/bin/bash
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$DIR/bin"
# Swap in a fresh inode so launchd sees the new code signature. Keep the
# working binary in place if compilation fails.
stage=$(mktemp -d "$DIR/bin/.build.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
swiftc -O "$DIR/MenuBar.swift" -o "$stage/nosleep-menubar"
mv -f "$stage/nosleep-menubar" "$DIR/bin/nosleep-menubar"
echo "Built $DIR/bin/nosleep-menubar"
