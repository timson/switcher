#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(cat "$ROOT_DIR/VERSION")"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid VERSION" >&2; exit 1; }
BASE="Switcher-$VERSION-macos-universal"
cd "$ROOT_DIR/dist"

# Check exactly the files about to be published, including their names.
shasum -a 256 "$BASE.zip" "$BASE.dmg" | cmp - SHA256SUMS.txt
DMG_SHA="$(awk 'NR == 2 { print $1 }' SHA256SUMS.txt)"

# The checked-in cask points to the last published DMG. Generate the next
# cask only after notarization and stapling have finished changing the file.
sed -E \
    -e "s/^  version .*/  version \"$VERSION\"/" \
    -e "s/^  sha256 .*/  sha256 \"$DMG_SHA\"/" \
    "$ROOT_DIR/packaging/homebrew/switcher.rb" > switcher.rb
grep -Fxq "  version \"$VERSION\"" switcher.rb
grep -Fxq "  sha256 \"$DMG_SHA\"" switcher.rb
ruby -c switcher.rb
