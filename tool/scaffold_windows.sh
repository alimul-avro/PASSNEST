#!/usr/bin/env bash
# Generates the Windows runner for PASSNEST on a machine that has the Flutter SDK.
# The runner is intentionally not hand-written: generated CMake/C++ is reproducible
# and is guaranteed to match the installed Flutter/Visual Studio versions.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v flutter >/dev/null 2>&1; then
  echo "ERROR: flutter is not on PATH. Install Flutter 3.27+ and run 'flutter doctor'." >&2
  exit 1
fi

if [ -d windows ]; then
  echo "windows/ already exists - nothing to do."
  exit 0
fi

PROJECT_NAME=$(sed -n 's/^name:[[:space:]]*//p' pubspec.yaml | head -1)
PROJECT_NAME=${PROJECT_NAME:-passnest}

TMP_DIR=$(mktemp -d)
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

echo "Scaffolding a temporary Flutter project ($PROJECT_NAME, com.passnest) ..."
flutter create \
  --platforms=windows \
  --project-name "$PROJECT_NAME" \
  --org com.passnest \
  "$TMP_DIR/scaffold" >/dev/null

echo "Copying windows/ into the project ..."
cp -R "$TMP_DIR/scaffold/windows" ./windows

# Present the product name rather than the package name in the native window.
if [ -f windows/runner/main.cpp ]; then
  sed -i 's/L"passnest"/L"PASSNEST"/g' windows/runner/main.cpp || true
fi
if [ -f windows/runner/Runner.rc ]; then
  sed -i 's/VALUE "FileDescription", "passnest"/VALUE "FileDescription", "PASSNEST"/' windows/runner/Runner.rc || true
  sed -i 's/VALUE "ProductName", "passnest"/VALUE "ProductName", "PASSNEST"/' windows/runner/Runner.rc || true
fi

echo "Done. Next:"
echo "  flutter pub get"
echo "  flutter analyze"
echo "  flutter run -d windows"
echo
echo "Optional custom icon: replace windows/runner/resources/app_icon.ico with a"
echo "PASSNEST .ico (256x256 recommended) before building a release."
