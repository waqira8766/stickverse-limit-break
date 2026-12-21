#!/usr/bin/env bash
# W23 — Run all exports and print a summary table.
# Exit nonzero only if BOTH linux and web fail. Android is non-blocking.
# Ownership: godot/tools_build/build_all.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

run() { # name script
  local name="$1" script="$2" out rc
  out="$("$HERE/$script" 2>&1)"; rc=$?
  echo "$out" | tail -2 | sed "s/^/  [$name] /"
  RESULT_LINE[$name]=$rc
  LAST_OUT[$name]="$out"
  return 0
}

declare -A RESULT_LINE LAST_OUT

run linux build_linux.sh
LINUX_RC=${RESULT_LINE[linux]}
run web build_web.sh
WEB_RC=${RESULT_LINE[web]}
run android build_android.sh
ANDROID_RC=${RESULT_LINE[android]}

BUILDS="$HERE/../builds"
size_of() { [ -e "$1" ] && stat -c%s "$1" || echo "-"; }

LINUX_ART="$BUILDS/linux/stickverse.x86_64"
WEB_TOTAL=$(du -sb "$BUILDS/web" 2>/dev/null | cut -f1); [ -n "${WEB_TOTAL:-}" ] || WEB_TOTAL="-"
APK="$BUILDS/android/stickverse.apk"
ANDROID_STATUS="SKIP"; [ -f "$APK" ] && ANDROID_STATUS="OK"

status() { [ "$1" -eq 0 ] && echo OK || echo FAIL; }
echo
echo "========================= BUILD SUMMARY =========================="
printf "%-8s | %-6s | %-34s | %-10s | %s\n" "preset" "status" "artifact" "size" "notes"
printf "%-8s | %-6s | %-34s | %-10s | %s\n" "Linux"  "$(status $LINUX_RC)"   "builds/linux/stickverse.x86_64" "$(size_of "$LINUX_ART")" "boot smoke-test in build_linux.sh"
printf "%-8s | %-6s | %-34s | %-10s | %s\n" "Web"    "$(status $WEB_RC)"     "builds/web/index.html (+wasm+pck)" "${WEB_TOTAL}" "served+cURL 200 check"
printf "%-8s | %-6s | %-34s | %-10s | %s\n" "Android" "$ANDROID_STATUS" "builds/android/stickverse.apk" "$(size_of "$APK")" "requires Android SDK + JDK17 + debug keystore (absent here)"
echo "=================================================================="

if [ "$LINUX_RC" -ne 0 ] && [ "$WEB_RC" -ne 0 ]; then
  echo "FAIL: both Linux and Web exports failed."
  exit 1
fi
echo "PASS: at least Linux or Web exported successfully."
exit 0
