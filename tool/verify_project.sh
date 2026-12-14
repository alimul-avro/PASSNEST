#!/usr/bin/env bash
# Static verification that runs without Flutter: import resolution, offline policy,
# asset declarations and placeholder scanning. Exit code 1 on any failure.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

failures=0
checks=0

pass() { checks=$((checks + 1)); printf 'ok    %s\n' "$1"; }
fail() { checks=$((checks + 1)); failures=$((failures + 1)); printf 'FAIL  %s\n' "$1"; }

echo "== Import resolution =="
missing_file=$(mktemp)
while IFS= read -r file; do
  dir=$(dirname "$file")
  while IFS= read -r uri; do
    [ -z "$uri" ] && continue
    case "$uri" in
      dart:*) continue ;;
      package:passnest/*)
        target="lib/${uri#package:passnest/}"
        [ -f "$target" ] || printf '%s -> %s\n' "$file" "$uri" >> "$missing_file"
        ;;
      package:*) continue ;;
      *)
        [ -f "$dir/$uri" ] || printf '%s -> %s\n' "$file" "$uri" >> "$missing_file"
        ;;
    esac
  done < <(grep -oE "^import '[^']+';" "$file" | cut -d"'" -f2)
done < <(find lib test -name '*.dart' | sort)

if [ -s "$missing_file" ]; then
  fail "unresolved imports:"
  sed 's/^/        /' "$missing_file"
else
  pass "every relative and package:passnest import resolves"
fi
rm -f "$missing_file"

echo
echo "== Offline policy =="
MANIFEST="android/app/src/main/AndroidManifest.xml"
if grep -qE '<uses-permission[^>]*android\.permission\.INTERNET' "$MANIFEST"; then
  fail "release manifest requests INTERNET"
else
  pass "release manifest has no INTERNET permission"
fi
if grep -q 'android.permission.USE_BIOMETRIC' "$MANIFEST"; then
  pass "biometric permission declared"
else
  fail "biometric permission missing"
fi
if grep -qE '^\s+(http|dio|firebase|sentry|amplitude|posthog|mixpanel|webview_flutter|url_launcher|connectivity_plus):' pubspec.yaml; then
  fail "pubspec declares a networking/analytics package"
else
  pass "no networking or analytics packages declared"
fi

echo
echo "== Source hygiene =="
if grep -rn "print(" lib --include='*.dart' | grep -v 'safe_logger.dart' >/dev/null; then
  fail "print() found in lib/"
else
  pass "no print() calls in lib/"
fi
if grep -rn "debugPrint(" lib --include='*.dart' | grep -v 'safe_logger.dart' >/dev/null; then
  fail "debugPrint() found outside SafeLogger"
else
  pass "logging goes through SafeLogger only"
fi
if grep -rniE "\\b(TODO|FIXME)\\b|not implemented|coming soon" lib --include='*.dart' >/dev/null; then
  fail "placeholder markers found in lib/"
  grep -rniE "\\b(TODO|FIXME)\\b|not implemented|coming soon" lib --include='*.dart' | head -10
else
  pass "no TODO/FIXME/placeholder markers in lib/"
fi
if grep -rn "withOpacity(" lib --include='*.dart' >/dev/null; then
  fail "deprecated withOpacity() usage"
else
  pass "no deprecated withOpacity() usage"
fi
if grep -rn "getExternalStorageDirectory\|getTemporaryDirectory" lib --include='*.dart' >/dev/null; then
  fail "vault storage may use external or temporary storage"
else
  pass "vault uses application support storage only"
fi

echo
echo "== Declared assets =="
assets_ok=1
while IFS= read -r asset; do
  [ -f "$asset" ] || { fail "declared asset missing: $asset"; assets_ok=0; }
done < <(sed -n 's/^[[:space:]]*- asset:[[:space:]]*//p' pubspec.yaml)
[ "$assets_ok" -eq 1 ] && pass "every declared font/asset file exists"

echo
echo "== Key files =="
for required in pubspec.yaml analysis_options.yaml lib/main.dart lib/app.dart \
  android/app/src/main/AndroidManifest.xml android/app/build.gradle \
  tool/scaffold_windows.sh tool/cleanup_source.sh tool/package_source.sh; do
  if [ -f "$required" ]; then
    pass "present: $required"
  else
    fail "missing: $required"
  fi
done

echo
if [ -d windows ]; then
  pass "windows/ runner present"
else
  printf 'note  windows/ runner absent (generate with tool/scaffold_windows.sh)\n'
fi

echo
echo "----------------------------------------"
echo "$checks checks, $failures failure(s)"
[ "$failures" -eq 0 ] || exit 1
