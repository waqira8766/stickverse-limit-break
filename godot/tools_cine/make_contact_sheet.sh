#!/usr/bin/env bash
# W52: 8-frame contact-sheet PNG + 1-second GIF preview from a rendered mp4.
# Usage: make_contact_sheet.sh <in.mp4> [out_prefix]
set -euo pipefail
IN="$1"
PREFIX="${2:-${IN%.mp4}.sheet}"

DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$IN")
# Sample exactly 8 frames evenly across the duration.
FPS8=$(awk -v d="$DUR" 'BEGIN{printf "%.6f", 8.0/d}')

ffmpeg -y -loglevel error -i "$IN" -vf "fps=${FPS8},scale=320:-2,tile=4x2" "${PREFIX}_grid.png"
# 1-second GIF preview from the first second.
ffmpeg -y -loglevel error -t 1 -i "$IN" -vf "fps=10,scale=480:-2:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse" "${PREFIX}_preview.gif"
echo "[sheet] $IN (duration=${DUR}s) -> ${PREFIX}_grid.png + ${PREFIX}_preview.gif"
