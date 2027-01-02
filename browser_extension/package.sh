#!/usr/bin/env bash
set -euo pipefail

EXT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$EXT_ROOT/.." && pwd)"
OUT_DIR="$REPO_ROOT/dist/extension"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$OUT_DIR"

SHARED_FILES=(background.js content.js ui.js passkey_page.js passkey_bridge.js popup.html popup.css popup.js)

# Chromium package
mkdir -p "$STAGE/chromium/icons"
cp "$EXT_ROOT/manifest.json" "$STAGE/chromium/manifest.json"
for f in "${SHARED_FILES[@]}"; do
  cp "$EXT_ROOT/$f" "$STAGE/chromium/$f"
done
cp "$EXT_ROOT"/icons/*.png "$STAGE/chromium/icons/"
(cd "$STAGE/chromium" && zip -qr "$OUT_DIR/passnest-extension-chromium.zip" .)

# Firefox package
mkdir -p "$STAGE/firefox/icons"
cp "$EXT_ROOT/manifest.firefox.json" "$STAGE/firefox/manifest.json"
for f in "${SHARED_FILES[@]}"; do
  cp "$EXT_ROOT/$f" "$STAGE/firefox/$f"
done
cp "$EXT_ROOT"/icons/*.png "$STAGE/firefox/icons/"
(cd "$STAGE/firefox" && zip -qr "$OUT_DIR/passnest-extension-firefox.xpi" .)

echo "Packaged Chromium extension: $OUT_DIR/passnest-extension-chromium.zip"
echo "Packaged Firefox extension:  $OUT_DIR/passnest-extension-firefox.xpi"
