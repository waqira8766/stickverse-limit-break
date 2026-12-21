#!/usr/bin/env bash
# W23 — Android arm64 debug APK export attempt.
# Android SDK/keystore are NOT part of this image; this script detects that,
# prints an actionable message, and exits 0 (soft-fail) so build_all continues.
# Ownership: godot/tools_build/build_android.sh
set -uo pipefail

GODOT="${GODOT_BIN:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$PROJECT_DIR/builds/android"
OUT_APK="$OUT_DIR/stickverse.apk"
TPL_DIR="${HOME}/.local/share/godot/export_templates/4.8.stable"

command -v "$GODOT" >/dev/null 2>&1 || GODOT="$(command -v godot || true)"
[ -x "$GODOT" ] || { echo "ERROR: Godot binary not found (set GODOT_BIN)."; exit 1; }

mkdir -p "$OUT_DIR"

echo "[1/3] Verifying export templates..."
for t in android_debug.apk android_release.apk; do
  if [ -f "$TPL_DIR/$t" ]; then echo "OK: template $t present"; else echo "MISSING template: $TPL_DIR/$t"; fi
done

echo "[2/3] Checking Android toolchain prerequisites..."
BLOCKERS=""
command -v java >/dev/null 2>&1 && java -version 2>&1 | head -1 || BLOCKERS="$BLOCKERS - JDK (need JDK 17+): apt install openjdk-17-jdk"
[ -n "${ANDROID_HOME:-}" ] && [ -d "${ANDROID_HOME:-}" ] || BLOCKERS="$BLOCKERS - Android SDK (need cmdline-tools + platform-tools + build-tools 34): https://developer.android.com/studio#command-line-tools (set ANDROID_HOME)"
command -v sdkmanager >/dev/null 2>&1 || true
[ -f "$HOME/.android/debug.keystore" ] || BLOCKERS="$BLOCKERS
 - Debug keystore: keytool -genkeypair -keystore ~/.android/debug.keystore -storepass android -keypass android -alias androiddebugkey -dname 'CN=Android Debug,O=Android,C=US'"

if [ -n "$BLOCKERS" ]; then
  echo
  echo "===================================================================="
  echo "ANDROID EXPORT BLOCKED. To enable it, install:"
  echo "$BLOCKERS"
  echo "Then set Editor Settings > Export > Android:"
  echo "  Android SDK Path = \$ANDROID_HOME, Debug Keystore fields left empty"
  echo "  (preset already uses prebuilt template; gradle build off)"
  echo "This is a known, expected blocker on this image — not a build failure."
  echo "===================================================================="
  echo "RESULT: android SKIPPED_TOOLCHAIN_MISSING (templates verified above)"
  exit 0
fi

echo "[3/3] Attempting debug APK export..."
"$GODOT" --headless --path "$PROJECT_DIR" --export-debug "Android" "$OUT_APK"
rc=$?
if [ $rc -eq 0 ] && [ -f "$OUT_APK" ]; then
  SIZE=$(stat -c%s "$OUT_APK")
  echo "RESULT: android OK ($SIZE bytes)"; exit 0
fi
echo "RESULT: android EXPORT_FAILED (exit=$rc) — see blocker message above for what to install."
exit 0  # soft-fail by design; build_all treats android as non-blocking
