#!/usr/bin/env bash
# record_clip.sh <scene.tscn|main> <out_basename> [seconds]
# Runs the game under xvfb with Movie Maker mode for N seconds at 60fps,
# then converts the AVI to mp4 (h264 yuv420p +faststart) and builds an
# 8-frame contact-sheet PNG grid. Prints "<mp4> <sheet>".
set -u
GODOT=${GODOT:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCENE_ARG="${1:-main}"
BASE="${2:-/tmp/opencode/clip}"
SECONDS_N="${3:-5}"
WIDTH="${CLIP_WIDTH:-1280}"
HEIGHT="${CLIP_HEIGHT:-720}"

case "$SCENE_ARG" in
  main) SCENE_RES="res://scenes/main.tscn" ;;
  */*)  SCENE_RES="$SCENE_ARG" ;;
  *)    SCENE_RES="res://$SCENE_ARG" ;;
esac

MP4="${BASE}.mp4"
SHEET="${BASE}_sheet.png"
WORK=$(mktemp -d /tmp/opencode/record_clip.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
AVI="$WORK/clip.avi"

TOTAL_FRAMES=$(( SECONDS_N * 60 ))
cd "$REPO_DIR"
xvfb-run -a "$GODOT" --path "$REPO_DIR" --resolution "${WIDTH}x${HEIGHT}" \
  --write-movie "$AVI" --fixed-fps 60 --quit-after "$TOTAL_FRAMES" \
  "$SCENE_RES" > "$WORK/godot.log" 2>&1
GODOT_RC=$?
if [ ! -s "$AVI" ]; then
  echo "record_clip: godot exited $GODOT_RC or produced no AVI; log tail:" >&2
  tail -20 "$WORK/godot.log" >&2
  exit 1
fi

ffmpeg -y -loglevel error -i "$AVI" -c:v libx264 -preset fast -crf 20 \
  -pix_fmt yuv420p -movflags +faststart -r 60 "$MP4"

# 8 evenly spaced frames tiled 4x2 as a contact sheet.
DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$AVI")
ffmpeg -y -loglevel error -i "$AVI" -vf \
  "fps=1,select='eq(n,0)+gte(t-prev_selected_t,${DUR}/8)',scale=320:180,tile=4x2" \
  -frames:v 1 "$SHEET"

[ -s "$MP4" ] || echo "record_clip: WARNING mp4 missing" >&2
[ -s "$SHEET" ] || echo "record_clip: WARNING sheet missing" >&2
echo "$MP4 $SHEET"
