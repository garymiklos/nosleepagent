#!/bin/bash
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$DIR/bin"
# Remove first: overwriting a binary that has already run in place keeps its
# old cached code signature, and launchd kills it (OS_REASON_CODESIGNING).
rm -f "$DIR/bin/nosleep-menubar"
swiftc -O "$DIR/MenuBar.swift" -o "$DIR/bin/nosleep-menubar"
echo "Built $DIR/bin/nosleep-menubar"
