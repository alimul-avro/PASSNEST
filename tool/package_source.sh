#!/usr/bin/env bash
# Packages the deliverable source into dist/ with a SHA-256 manifest.
# Excludes toolchain caches, build output, VCS metadata and any local vault/backup files.
set -euo pipefail
cd "$(dirname "$0")/.."

RAW_VERSION=$(sed -n 's/^version:[[:space:]]*//p' pubspec.yaml | head -1)
VERSION=${RAW_VERSION%%+*}
VERSION=${VERSION//./-}
STAMP=$(date +%Y%m%d-%H%M)
NAME="passnest-source-${VERSION:-0.2.0}-${STAMP}"
STAGE="dist/$NAME"

mkdir -p "$STAGE"

copy_tree() {
  tar \
    --exclude='./.git' \
    --exclude='./.git/*' \
    --exclude='./.tooling' \
    --exclude='./.tooling/*' \
    --exclude='./.freebuff' \
    --exclude='./.freebuff/*' \
    --exclude='./.cloud-attachments' \
    --exclude='./.cloud-attachments/*' \
    --exclude='./.dart_tool' \
    --exclude='./.dart_tool/*' \
    --exclude='./.gradle' \
    --exclude='./.gradle/*' \
    --exclude='./android/.gradle' \
    --exclude='./android/.gradle/*' \
    --exclude='./android/.kotlin' \
    --exclude='./android/.kotlin/*' \
    --exclude='./android/build' \
    --exclude='./android/build/*' \
    --exclude='./android/app/.cxx' \
    --exclude='./android/app/.cxx/*' \
    --exclude='./windows/flutter/ephemeral' \
    --exclude='./windows/flutter/ephemeral/*' \
    --exclude='./.flutter-plugins' \
    --exclude='./.flutter-plugins-dependencies' \
    --exclude='./.qa' \
    --exclude='./.qa/*' \
    --exclude='./build' \
    --exclude='./build/*' \
    --exclude='./dist' \
    --exclude='./dist/*' \
    --exclude='*/hs_err_pid*.log' \
    --exclude='./android/hs_err_pid*.log' \
    --exclude='*.pnvault' \
    --exclude='*.vault' \
    --exclude='*.jks' \
    --exclude='*.keystore' \
    --exclude='./android/local.properties' \
    --exclude='./android/key.properties' \
    --exclude='*.iml' \
    --exclude='./.idea' \
    --exclude='./.idea/*' \
    --exclude='*.log' \
    -cf - . | (cd "$STAGE" && tar -xf -)
}

copy_tree

# Integrity manifest: one line per file, sorted, relative to the package root.
(
  cd "$STAGE"
  find . -type f ! -name 'SHA256SUMS.txt' -print0 |
    sort -z |
    xargs -0 sha256sum > SHA256SUMS.txt
)

FILE_COUNT=$(wc -l < "$STAGE/SHA256SUMS.txt")
echo "staged $FILE_COUNT files in $STAGE"

if command -v zip >/dev/null 2>&1; then
  (cd dist && zip -qr "$NAME.zip" "$NAME")
  echo "archive: dist/$NAME.zip"
elif command -v jar >/dev/null 2>&1; then
  # No Info-ZIP but a JDK is present: `jar` writes standard '/' separators and
  # is readable on Windows, macOS and Linux alike.
  (cd "$STAGE" && jar --create --file "../$NAME.zip" -M -C . .)
  echo "archive: dist/$NAME.zip (jar)"
elif command -v powershell >/dev/null 2>&1; then
  # Last resort on Windows: Compress-Archive stores backslash separators, which
  # non-Windows unzip tools may reject. Prefer zip or jar.
  powershell -NoProfile -Command "Compress-Archive -Path '$(pwd -W 2>/dev/null || pwd)/$STAGE/*' -DestinationPath '$(pwd -W 2>/dev/null || pwd)/dist/$NAME.zip' -Force" >/dev/null
  echo "archive: dist/$NAME.zip (powershell - backslash separators)"
else
  (cd dist && tar -czf "$NAME.tar.gz" "$NAME")
  echo "zip not available; archive: dist/$NAME.tar.gz"
fi

echo "SHA-256 of the manifest:"
sha256sum "$STAGE/SHA256SUMS.txt"
