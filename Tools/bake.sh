#!/bin/sh
# Re-bake the film stocks from Latent's Swift source. Run from anywhere:
#   Tools/bake.sh [path to Latent/Film]
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FILM="${1:-$HOME/Developer/Cam/Latent/Film}"
mkdir -p "$ROOT/build"
xcrun swiftc -O -o "$ROOT/build/bake" \
  "$FILM/FilmStock.swift" "$FILM/LUT.swift" \
  "$ROOT/Tools/bake/Stubs.swift" "$ROOT/Tools/bake/main.swift"
"$ROOT/build/bake" "$ROOT/Resources"
