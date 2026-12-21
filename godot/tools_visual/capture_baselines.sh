#!/usr/bin/env bash
# capture_baselines.sh [out_dir] — render every UI/fight scene deterministically
# into out_dir (default godot/docs/baselines) at 1280x720, frame 60 (1s in).
#
# Determinism: fixed resolution, Movie-Maker fixed 60 fps, fixed sampled frame
# index. See godot/docs/VISUAL_REGRESSION.md for known nondeterminism.
set -u
GODOT=${GODOT:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-$REPO_DIR/godot/docs/baselines}"
FRAME_INDEX=${FRAME_INDEX:-57}  # 0-based; last frame of a 58-frame --quit-after capture (~1s)
WIDTH=${WIDTH:-1280}
HEIGHT=${HEIGHT:-720}
mkdir -p "$OUT_DIR"

# Scene list: name:res-path. Add new scenes here.
SCENES=(
  "main:scenes/main.tscn"
  "ui_hud:scenes/ui/hud.tscn"
  "ui_touch_overlay:scenes/ui/touch_overlay.tscn"
  "ui_ext_remap_panel:scenes/ui_ext/remap_panel.tscn"
  "ui_ext_round_intro:scenes/ui_ext/round_intro.tscn"
  "ui_ext_versus:scenes/ui_ext/versus.tscn"
  "training:scenes/training/training.tscn"
)

render_one() {
  local name="$1" res_path="$2"
  local avi="/tmp/opencode/vr_${name}.avi"
  xvfb-run -a "$GODOT" --path "$REPO_DIR" --resolution "${WIDTH}x${HEIGHT}" \
    --write-movie "$avi" --fixed-fps 60 --quit-after "$FRAME_INDEX" \
    "res://$res_path" > "/tmp/opencode/vr_${name}.log" 2>&1
  if [ ! -s "$avi" ]; then
    echo "  WARN: $name produced no AVI (see /tmp/opencode/vr_${name}.log)" >&2
    return 1
  fi
  ffmpeg -y -loglevel error -sseof -0.2 -i "$avi" \
    -vf "select='eq(n\\,0)',scale=${WIDTH}:${HEIGHT}" \
    -update 1 -frames:v 1 "$OUT_DIR/${name}.png" || return 1
  if [ ! -s "$OUT_DIR/${name}.png" ]; then
    echo "  ERROR: $name: ffmpeg produced no PNG (frame $FRAME_INDEX)" >&2
    return 1
  fi
  echo "  captured $name -> $OUT_DIR/${name}.png"
}

fail=0
for entry in "${SCENES[@]}"; do
  name="${entry%%:*}"
  res="${entry#*:}"
  if [ ! -f "$REPO_DIR/$res" ]; then
    echo "SKIP $name ($res missing)"
    continue
  fi
  render_one "$name" "$res" || fail=1
done
exit $fail
