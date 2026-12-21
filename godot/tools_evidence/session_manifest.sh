#!/usr/bin/env bash
# session_manifest.sh — write godot/docs/EVIDENCE_MANIFEST.md with a build id,
# godot version, and placeholders pointing at the latest evidence artifacts.
set -u
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT=${GODOT:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}
DOCS="$REPO_DIR/docs"
OUT="$DOCS/EVIDENCE_MANIFEST.md"
mkdir -p "$DOCS"

BUILD_ID=$(date +%s)
STAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
GD_VER=$("$GODOT" --version 2>/dev/null || echo "version-unavailable")

SHOT=$(ls -t /tmp/opencode/*.png "$REPO_DIR"/../screenshots/*.png 2>/dev/null | head -1 || true)
CLIP=$(ls -t /tmp/opencode/*.mp4 2>/dev/null | head -1 || true)

cat > "$OUT" <<EOF
# Godot Build Evidence Manifest

- **Build ID:** \`gb-${BUILD_ID}\`
- **Generated (UTC):** ${STAMP}
- **Godot version:** ${GD_VER}
- **Project:** ${REPO_DIR}

## Latest screenshot
\`\`\`
${SHOT:-<no png found — run tools_evidence/capture_frame.sh>}
\`\`\`

## Latest mp4 clip
\`\`\`
${CLIP:-<no mp4 found — run tools_evidence/record_clip.sh>}
\`\`\`

## Test results (paste from run_checks.sh)
\`\`\`
<run: tools_evidence/run_checks.sh and paste the RESULT lines here>
\`\`\`

## Missing refs check
\`\`\`
<run: godot --headless -s tools_evidence/missing_refs.gd and paste RESULT line>
\`\`\`
EOF
echo "$OUT"
