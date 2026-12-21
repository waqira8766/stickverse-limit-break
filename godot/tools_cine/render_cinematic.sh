#!/usr/bin/env bash
# W52: render one deterministic cinematic for a fighter.
# Usage: render_cinematic.sh <fighter_id> <out.mp4> [--fps 60] [--res 1920x1080] [--timecode]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
GODOT="${GODOT_BIN:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}"
command -v "$GODOT" >/dev/null 2>&1 || GODOT="$(command -v godot)"

FIGHTER="goku"
OUT="movie.mp4"
FPS=60
W=1920; H=1080
TIMECODE=0
while [[ $# -gt 0 ]]; do
	case "$1" in
		--fps) FPS="$2"; shift 2 ;;
		--res) W="${2%x*}"; H="${2#*x}"; shift 2 ;;
		--timecode) TIMECODE=1; shift ;;
		-*) echo "unknown flag: $1" >&2; exit 2 ;;
		*) if [[ -z "${SET_ID:-}" ]]; then FIGHTER="$1"; SET_ID=1; else OUT="$1"; SET_ID=2; fi; shift ;;
	esac
done
[[ -n "${SET_ID:-}" && "$SET_ID" == 2 ]] || { echo "usage: render_cinematic.sh <fighter_id> <out.mp4> [--fps 60] [--res 1920x1080] [--timecode]" >&2; exit 2; }

mkdir -p "$(dirname "$OUT")"
RAW="${OUT%.mp4}.raw.avi"

echo "[cine] rendering $FIGHTER at ${W}x${H} @${FPS}fps (Godot Movie Maker, xvfb)..."
CINE_FIGHTER_ID="$FIGHTER" xvfb-run -a -s "-screen 0 ${W}x${H}x24" "$GODOT" \
	--path "$ROOT" \
	--resolution "${W}x${H}" \
	--fixed-fps "$FPS" \
	--write-movie "$RAW" \
	res://scenes/cine/capture.tscn 2>&1 | grep -Ev "^$|Godot Engine|OpenGL|Vulkan" || true

# FFmpeg: h264 high, yuv420p, CRF 18, +faststart; optional timecode burn.
FILTERS="format=yuv420p"
if [[ "$TIMECODE" == 1 ]]; then
	FILTERS="drawtext=text='%{pts\\:hms}':fontsize=36:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=8:x=(w-tw)/2:y=h-th-24,format=yuv420p"
fi
ffmpeg -y -loglevel error -i "$RAW" -vf "$FILTERS" \
	-c:v libx264 -profile:v high -crf 18 -preset medium -movflags +faststart "$OUT"
rm -f "$RAW"

DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUT")
SIZE=$(du -h "$OUT" | cut -f1)
HERO="${OUT%.mp4}.hero.png"
MID=$(awk -v d="$DUR" 'BEGIN{printf "%.2f", d/2}')
ffmpeg -y -loglevel error -ss "$MID" -i "$OUT" -frames:v 1 "$HERO"
echo "[cine] done: $FIGHTER -> $OUT | duration=${DUR}s size=$SIZE hero_frame=$HERO"
