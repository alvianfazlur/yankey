#!/bin/bash
# Build, publish a GitHub release, then point the cask at it.
# Usage: Scripts/release.sh <version>   (commit your source changes first)
set -euo pipefail

VERSION="${1:?usage: Scripts/release.sh <version>}"
cd "$(dirname "$0")/.."

[ -z "$(git status --porcelain)" ] || { echo "working tree not clean: commit first" >&2; exit 1; }

Scripts/build-app.sh "$VERSION"
ZIP="dist/YanKey-$VERSION.zip"
SHA="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"

# Release first, so the cask never points at a missing asset.
git push origin main
gh release create "v$VERSION" "$ZIP" --title "YanKey $VERSION" --generate-notes

sed -i '' -E "s/^(  version \").*(\")/\1$VERSION\2/; s/^(  sha256 \").*(\")/\1$SHA\2/" Casks/yankey.rb
git add Casks/yankey.rb
git commit -m "chore: cask $VERSION"
git push origin main

echo "released $VERSION. Update with: brew update && brew upgrade --cask yankey"
