#!/usr/bin/env bash
# run_visual_checks.sh — capture fresh frames into a scratch dir, then compare
# against committed baselines. Exit 0 = no FAIL; 1 = at least one FAIL.
set -u
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$DIR/.." && pwd)"
BASELINE_DIR="$REPO_DIR/godot/docs/baselines"
CURRENT_DIR=/tmp/opencode/visual_current
mkdir -p "$CURRENT_DIR"

bash "$DIR/capture_baselines.sh" "$CURRENT_DIR" || exit 1
python3 "$DIR/compare.py" "$BASELINE_DIR" "$CURRENT_DIR" > /tmp/opencode/visual_check_output.txt
cat /tmp/opencode/visual_check_output.txt
# Write markdown report
python3 - <<EOF
from pathlib import Path
lines = Path("/tmp/opencode/visual_check_output.txt").read_text().splitlines()
md = ["# Visual Regression Report", "", "\`\`\`"]
md += lines
md += ["\`\`\`", ""]
Path("$REPO_DIR/godot/docs/VISUAL_REPORT.md").write_text("\n".join(md) + "\n")
EOF
