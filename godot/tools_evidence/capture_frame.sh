#!/usr/bin/env bash
# capture_frame.sh <scene.tscn|main> <out.png> [width height]
# Renders a scene under xvfb with Movie Maker mode, extracts one PNG frame.
# Tolerant of unfinished worker scripts: reports godot errors but still exits 0
# on success of the PNG extraction; nonzero if no PNG was produced.
set -u
GODOT=${GODOT:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCENE_ARG="${1:-main}"
OUT_PNG="${2:-/tmp/opencode/capture_frame.png}"
WIDTH="${3:-1280}"
HEIGHT="${4:-720}"
FRAME_INDEX="${CAPTURE_FRAME_INDEX:-60}"   # 60 = 1s into a 60fps movie
DURATION_S="${CAPTURE_DURATION_S:-2}"

case "$SCENE_ARG" in
  main) SCENE_RES="res://scenes/main.tscn" ;;
  */*)  SCENE_RES="$SCENE_ARG" ;;
  *)    SCENE_RES="res://$SCENE_ARG" ;;
esac

WORK=$(mktemp -d /tmp/opencode/capture_frame.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
AVI="$WORK/capture.avi"

# --quit-after frames keeps runtime bounded; Movie Maker forces fixed fps.
TOTAL_FRAMES=$(( DURATION_S * 60 ))
cd "$REPO_DIR"
xvfb-run -a "$GODOT" --path "$REPO_DIR" --resolution "${WIDTH}x${HEIGHT}" \
  --write-movie "$AVI" --fixed-fps 60 --quit-after "$TOTAL_FRAMES" \
  "$SCENE_RES" > "$WORK/godot.log" 2>&1
GODOT_RC=$?
if [ $GODOT_RC -ne 0 ] || [ ! -s "$AVI" ]; then
  echo "capture_frame: godot exited $GODOT_RC or produced no AVI; log tail:" >&2
  tail -20 "$WORK/godot.log" >&2
  exit 1
fi

ffmpeg -y -loglevel error -i "$AVI" \
  -vf "select='eq(n\\,${FRAME_INDEX})',scale=${WIDTH}:${HEIGHT}" \
  -frames:v 1 "$OUT_PNG"
if [ ! -s "$OUT_PNG" ]; then
  # Frame index may exceed captured length; fall back to the last frame.
  ffmpeg -y -loglevel error -sseof -0.2 -i "$AVI" -update 1 -frames:v 1 "$OUT_PNG"
fi
if [ ! -s "$OUT_PNG" ]; then
  echo "capture_frame: PNG extraction failed" >&2
  exit 1
fi
echo "$OUT_PNG"
