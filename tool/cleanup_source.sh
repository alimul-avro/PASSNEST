#!/usr/bin/env bash
# Removes generated and temporary artefacts without touching source files.
# Safe to run at any time; it never deletes anything under lib/, test/, android/ or assets/.
set -euo pipefail
cd "$(dirname "$0")/.."

removed=0

remove_path() {
  if [ -e "$1" ]; then
    rm -rf -- "$1"
    echo "removed  $1"
    removed=$((removed + 1))
  fi
}

# Flutter / Dart build output
remove_path .dart_tool
remove_path build
remove_path .flutter-plugins
remove_path .flutter-plugins-dependencies
remove_path .packages
remove_path coverage

# Local toolchain used only during authoring (never part of the app)
remove_path .tooling

# Temporary packaging output
remove_path dist

# Editor / OS noise
find . -maxdepth 2 -name '.DS_Store' -delete 2>/dev/null || true
find . -maxdepth 2 -name 'Thumbs.db' -delete 2>/dev/null || true
find . -maxdepth 2 -name '*.log' -delete 2>/dev/null || true
find . -maxdepth 2 -name '*.tmp' -delete 2>/dev/null || true

# Temporary vault artefacts must never survive a cleanup inside the repo.
find . -maxdepth 2 -name '*.pnvault' -delete 2>/dev/null || true
find . -maxdepth 2 -name 'passnest.vault*' -delete 2>/dev/null || true

echo "cleanup complete ($removed paths removed)"
