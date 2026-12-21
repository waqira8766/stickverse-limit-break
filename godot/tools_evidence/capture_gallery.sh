#!/usr/bin/env bash
# capture_gallery.sh [out_dir] — F20 visual-evidence gallery.
# Renders every entry point under xvfb at 1280x720 (Movie Maker, fixed 60 fps),
# extracts one settled frame (1s in), saves to docs/evidence_f20/ and records
# byte sizes in manifest.txt. Tolerant of broken scenes: logs, keeps going.
set -u
GODOT=${GODOT:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-$REPO_DIR/docs/evidence_f20}"
FRAME_INDEX=${FRAME_INDEX:-60}   # 0-based frame 60 = 1s into the movie
TOTAL_FRAMES=$(( FRAME_INDEX + 1 ))
WIDTH=1280
HEIGHT=720
mkdir -p "$OUT_DIR"

# name:mode:scene:extra_user_args
ENTRY_POINTS=(
  "main_menu:scene:scenes/main.tscn:"
  "fight_goku_vs_naruto:fight:scenes/main.tscn:--fight --p1=goku --p2=naruto"
  "fight_vegeta_vs_luffy:fight:scenes/main.tscn:--fight --p1=vegeta --p2=luffy"
  "fight_ichigo_vs_dio:fight:scenes/main.tscn:--fight --p1=ichigo --p2=dio"
  "training:scene:scenes/training/training.tscn:"
)
# Append every UI scene (standalone).
for f in "$REPO_DIR"/scenes/ui/*.tscn "$REPO_DIR"/scenes/ui_ext/*.tscn; do
  rel="${f#"$REPO_DIR"/}"
  name="ui_$(basename "${rel%.tscn}")"
  ENTRY_POINTS+=("$name:scene:$rel:")
done

MANIFEST="$OUT_DIR/manifest.txt"
: > "$MANIFEST"
fail=0

render_one() {
  local name="$1" mode="$2" scene="$3" extra="$4"
  local work avi png log
  work=$(mktemp -d /tmp/opencode/f20_capture.XXXXXX)
  avi="$work/capture.avi"
  log="$OUT_DIR/${name}.log"
  png="$OUT_DIR/${name}.png"
  cd "$REPO_DIR"
  if [ "$mode" = "fight" ]; then
    # shellcheck disable=SC2086
    xvfb-run -a "$GODOT" --path "$REPO_DIR" --resolution "${WIDTH}x${HEIGHT}" \
      --write-movie "$avi" --fixed-fps 60 --quit-after "$TOTAL_FRAMES" \
      "res://$scene" ++ $extra > "$log" 2>&1
  else
    xvfb-run -a "$GODOT" --path "$REPO_DIR" --resolution "${WIDTH}x${HEIGHT}" \
      --write-movie "$avi" --fixed-fps 60 --quit-after "$TOTAL_FRAMES" \
      "res://$scene" > "$log" 2>&1
  fi
  rc=$?
  if [ ! -s "$avi" ]; then
    echo "FAIL $name: godot rc=$rc, no AVI (log: $log)" >&2
    tail -5 "$log" >&2
    rm -rf "$work"; return 1
  fi
  ffmpeg -y -loglevel error -i "$avi" \
    -vf "select='eq(n\\,${FRAME_INDEX})',scale=${WIDTH}:${HEIGHT}" \
    -frames:v 1 "$png"
  if [ ! -s "$png" ]; then
    ffmpeg -y -loglevel error -sseof -0.2 -i "$avi" -update 1 -frames:v 1 "$png"
  fi
  rm -rf "$work"
  if [ ! -s "$png" ]; then
    echo "FAIL $name: no PNG extracted" >&2
    return 1
  fi
  bytes=$(stat -c%s "$png")
  printf '%-28s %10d B  %s\n' "$name" "$bytes" "$png" >> "$MANIFEST"
  echo "OK   $name ($bytes B)"
  return 0
}

for entry in "${ENTRY_POINTS[@]}"; do
  IFS=':' read -r name mode scene extra <<< "$entry"
  if [ ! -f "$REPO_DIR/$scene" ]; then
    echo "SKIP $name ($scene missing)" >&2
    fail=1; continue
  fi
  render_one "$name" "$mode" "$scene" "$extra" || fail=1
done

echo "--- manifest ($MANIFEST) ---"
cat "$MANIFEST"
exit $fail
