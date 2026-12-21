#!/usr/bin/env bash
# =============================================================================
# audit_attribution.sh — licence-completeness gate for godot/assets/
# =============================================================================
# AGENTS.md: every third-party/generated asset must be documented. This
# script reads the machine-readable manifest (pattern + expected count per
# category) from the <!-- MANIFEST:BEGIN/END --> block of
# godot/docs/ATTRIBUTION_GODOT.md, then checks that EVERY file under
# godot/assets/ matches at least one pattern, and that per-category counts
# match the documented expectations. *.import sidecars are audited too, as
# their own categories.
#
# Exit 0 = all files accounted for and counts match.
# Exit 1 = any unaccounted file or count drift (file list printed).
#
# Usage: bash godot/tools_asset/audit_attribution.sh
# =============================================================================
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ASSET_ROOT="$REPO_ROOT/godot/assets"
DOC="$REPO_ROOT/godot/docs/ATTRIBUTION_GODOT.md"

[[ -d "$ASSET_ROOT" ]] || { echo "FAIL: $ASSET_ROOT not found" >&2; exit 1; }
[[ -f "$DOC" ]] || { echo "FAIL: $DOC not found" >&2; exit 1; }

# Parse `- <label>: pattern `<ERE>` expected <N>` lines from the manifest.
declare -A PATTERNS=() EXPECTED=() ORDER=()
while IFS= read -r line; do
    label="$(sed -nE 's/^- ([a-z-]+): pattern .*/\1/p' <<<"$line")"
    [[ -n "$label" ]] || continue
    pat="$(sed -nE "s/^- $label: pattern \`(.*)\` expected ([0-9]+).*/\1/p" <<<"$line")"
    cnt="$(sed -nE "s/^- $label: pattern \`(.*)\` expected ([0-9]+).*/\2/p" <<<"$line")"
    PATTERNS["$label"]="$pat"
    EXPECTED["$label"]="$cnt"
    ORDER[${#ORDER[@]}]="$label"
done < <(sed -n '/<!-- MANIFEST:BEGIN -->/,/<!-- MANIFEST:END -->/p' "$DOC")

if [[ ${#PATTERNS[@]} -eq 0 ]]; then
    echo "FAIL: no manifest patterns found in $DOC (MANIFEST block missing/empty)" >&2
    exit 1
fi

cd "$ASSET_ROOT"
mapfile -t FILES < <(find . -type f | sed 's|^\./||' | sort)

declare -A COUNT=()
UNACCOUNTED=()
for f in "${FILES[@]}"; do
    matched=""
    for label in "${ORDER[@]}"; do
        if [[ "$f" =~ ${PATTERNS[$label]} ]]; then
            matched="$label"
            COUNT["$label"]=$(( ${COUNT["$label"]:-0} + 1 ))
            break
        fi
    done
    if [[ -z "$matched" ]]; then
        UNACCOUNTED+=("$f")
    fi
done

total=${#FILES[@]}
sidecars=0
for label in "${ORDER[@]}"; do
    [[ "$label" == *-import ]] && sidecars=$(( sidecars + ${COUNT[$label]:-0} ))
done
content=$(( total - sidecars ))

echo "== attribution audit: godot/assets/ =="
echo "files scanned: $total ($content content + $sidecars .import sidecars)"
for label in "${ORDER[@]}"; do
    got="${COUNT[$label]:-0}"
    want="${EXPECTED[$label]}"
    status="ok"
    [[ "$got" == "$want" ]] || status="MISMATCH (doc expects $want)"
    printf '  %-16s %4d  %s\n' "$label" "$got" "$status"
done

rc=0
drifts=0
for label in "${ORDER[@]}"; do
    if [[ "${COUNT[$label]:-0}" != "${EXPECTED[$label]}" ]]; then
        echo "COUNT DRIFT: $label expected ${EXPECTED[$label]}, found ${COUNT[$label]:-0} (update ATTRIBUTION_GODOT.md)"
        rc=1
        drifts=$(( drifts + 1 ))
    fi
done

if [[ ${#UNACCOUNTED[@]} -gt 0 ]]; then
    echo "UNACCOUNTED FILES (${#UNACCOUNTED[@]}) — extend a manifest pattern or add an attribution row:"
    for f in "${UNACCOUNTED[@]}"; do
        echo "  - $f"
    done
    rc=1
else
    echo "unaccounted files: 0"
fi
echo "result: $([[ $rc -eq 0 ]] && echo PASS || echo FAIL)"
exit "$rc"
