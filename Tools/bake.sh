#!/bin/sh
# Re-bake the film stocks from Latent's Swift source. Run from anywhere:
#   Tools/bake.sh [path to a clone of github.com/Greatdino11/Latent]
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LATENT="${1:-$HOME/Developer/Cam}"
# The last Latent before Physical Gold, Street and Memory. Those films need more than one table, so they aren't here.
COMMIT=3738b32
SRC="$ROOT/build/latent"
mkdir -p "$SRC"
for f in FilmStock LUT; do git -C "$LATENT" show "$COMMIT:Latent/Film/$f.swift" > "$SRC/$f.swift"; done
xcrun swiftc -O -o "$ROOT/build/bake" \
  "$SRC/FilmStock.swift" "$SRC/LUT.swift" \
  "$ROOT/Tools/bake/Stubs.swift" "$ROOT/Tools/bake/main.swift"
"$ROOT/build/bake" "$ROOT/Resources"
