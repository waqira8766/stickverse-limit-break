#!/usr/bin/env bash
# W56 — Web export optimization: compression, wrapper patch, deploy headers.
# Owns: godot/tools_build/web_optimize.sh, godot/web/, godot/docs/WEB_BUILD.md
# Does NOT touch godot/export_presets.cfg or build_web.sh (W23 owns both).
#
# Usage: tools_build/web_optimize.sh [--no-export]
#   default: delegates the export to W23's build_web.sh when present,
#   else runs `godot --export-release "Web"` directly.
#   --no-export: skip the export step, only optimize existing artifacts.
set -uo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$PROJECT_DIR/builds/web"
WEB_SRC="$PROJECT_DIR/web"
GODOT="${GODOT_BIN:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}"
BUILD_WEB="$PROJECT_DIR/tools_build/build_web.sh"
NO_EXPORT=0
[ "${1:-}" = "--no-export" ] && NO_EXPORT=1

log() { echo "[web-opt] $*"; }

# ---------------------------------------------------------------- 1. export
if [ "$NO_EXPORT" -eq 0 ]; then
  if [ -f "$BUILD_WEB" ]; then
    log "Delegating export to W23's build_web.sh..."
    if ! bash "$BUILD_WEB"; then
      log "FAIL: build_web.sh failed — continuing with whatever artifacts exist."
    fi
  else
    command -v "$GODOT" >/dev/null 2>&1 || GODOT="$(command -v godot || true)"
    [ -x "$GODOT" ] || { echo "ERROR: no build_web.sh and no Godot binary (set GODOT_BIN)."; exit 1; }
    log "Running godot --export-release Web directly..."
    "$GODOT" --headless --path "$PROJECT_DIR" --export-release "Web" "$OUT_DIR/index.html" \
      || { echo "ERROR: export failed"; exit 1; }
  fi
else
  log "--no-export: using existing artifacts in $OUT_DIR"
fi

[ -d "$OUT_DIR" ] || { echo "ERROR: $OUT_DIR missing — nothing to optimize."; exit 1; }

# --------------------------------------------------- 2. gzip + brotli pass
# Precompressed .gz/.br let hosts serve them with Content-Encoding without
# paying per-request CPU. Brotli CLI is preferred; python brotli is the fallback.
brotli_compress() {
  if command -v brotli >/dev/null 2>&1; then
    brotli -q 11 -c "$1" > "$2"
  else
    python3 - "$1" "$2" <<'PYEOF'
import sys, brotli
data = open(sys.argv[1], "rb").read()
open(sys.argv[2], "wb").write(brotli.compress(data, quality=11))
PYEOF
  fi
}

TARGETS="index.wasm index.pck index.js index.audio.worklet.js index.audio.position.worklet.js"
declare -A SZ_ORIG SZ_GZ SZ_BR
TOTAL_ORIG=0 TOTAL_GZ=0 TOTAL_BR=0

echo
echo "=== Compression report (bytes) ==="
printf "%-34s %12s %12s %12s %7s\n" "file" "original" "gzip -9" "brotli -11" "br %"
for f in $TARGETS; do
  [ -f "$OUT_DIR/$f" ] || continue
  gzip -9 -c "$OUT_DIR/$f" > "$OUT_DIR/$f.gz"
  brotli_compress "$OUT_DIR/$f" "$OUT_DIR/$f.br"
  o=$(stat -c%s "$OUT_DIR/$f"); g=$(stat -c%s "$OUT_DIR/$f.gz"); b=$(stat -c%s "$OUT_DIR/$f.br")
  SZ_ORIG[$f]=$o; SZ_GZ[$f]=$g; SZ_BR[$f]=$b
  TOTAL_ORIG=$((TOTAL_ORIG+o)); TOTAL_GZ=$((TOTAL_GZ+g)); TOTAL_BR=$((TOTAL_BR+b))
  pct=$(( b * 100 / (o>0?o:1) ))
  printf "%-34s %12s %12s %12s %6s%%\n" "$f" "$o" "$g" "$b" "$pct"
done
if [ "$TOTAL_ORIG" -gt 0 ]; then
  printf "%-34s %12s %12s %12s %6s%%\n" "TOTAL (core files)" "$TOTAL_ORIG" "$TOTAL_GZ" "$TOTAL_BR" "$((TOTAL_BR*100/TOTAL_ORIG))%"
fi
echo "(Serve .br with 'Content-Encoding: br', .gz with 'Content-Encoding: gzip'.)"

# ------------------------------------------- 3. index.html wrapper patch
# The Godot-generated loader already has canvas + progress + status. We patch
# idempotently: keyboard focus handoff (click/tabindex) so the game gets input
# without a second click after load. Never regenerate the whole page.
patch_wrapper() {
  local f="$OUT_DIR/index.html"
  [ -f "$f" ] || { log "WARN: index.html missing; export pending — wrapper not patched."; return 1; }
  if grep -q 'data-w56-focus-patch' "$f"; then
    log "index.html focus patch already present."
    return 0
  fi
  python3 - "$f" <<'PYEOF'
import sys, re
path = sys.argv[1]
html = open(path, encoding="utf-8").read()
patch = """
<script type="text/javascript" data-w56-focus-patch="1">// W56: hand keyboard focus to the canvas as soon as the engine starts.
(function() {
	var canvas = document.getElementById('canvas');
	if (!canvas) return;
	canvas.setAttribute('tabindex', '0');
	function focusCanvas() { canvas.focus(); }
	canvas.addEventListener('mousedown', focusCanvas);
	window.addEventListener('message', function() { focusCanvas(); });
})();
</script>
"""
open(path, "w", encoding="utf-8").write(html.replace("</body>", patch + "</body>"))
print("patched")
PYEOF
  [ $? -eq 0 ] && log "index.html: focus patch applied."
}
patch_wrapper || true

# ------------------------------------------- 4. deploy headers (godot/web/)
mkdir -p "$WEB_SRC"
# NOTE: current preset (W23-owned) sets variant/thread_support=false, so this
# build does NOT strictly require COOP/COEP. They are included anyway: they are
# mandatory if threads are ever enabled, and harmless for shared-array-buffer
# availability. Remove them to serve on hosts where you cannot set headers.
cat > "$WEB_SRC/.htaccess" <<'EOF'
# W56 — Apache deploy headers for the Stickverse web build.
# MIME types (required: browsers refuse to stream mis-typed wasm)
AddType application/wasm .wasm
AddType application/javascript .js
AddType application/octet-stream .pck
# Precompressed variants
<IfModule mod_headers.c>
	# Single-threaded build (variant/thread_support=false): COOP/COEP optional.
	# Keep them enabled — they become mandatory the moment thread support is on.
	Header always set Cross-Origin-Opener-Policy "same-origin"
	Header always set Cross-Origin-Embedder-Policy "require-corp"
	<FilesMatch "\.wasm(\.br|\.gz)?$">
		Header always set Content-Type "application/wasm"
	</FilesMatch>
	# Serve precompressed files when the client accepts the encoding
	<FilesMatch "\.js\.br$">
		Header set Content-Encoding "br"
		Header set Content-Type "application/javascript"
	</FilesMatch>
	<FilesMatch "\.wasm\.br$">
		Header set Content-Encoding "br"
		Header set Content-Type "application/wasm"
	</FilesMatch>
	<FilesMatch "\.js\.gz$">
		Header set Content-Encoding "gzip"
		Header set Content-Type "application/javascript"
	</FilesMatch>
	<FilesMatch "\.wasm\.gz$">
		Header set Content-Encoding "gzip"
		Header set Content-Type "application/wasm"
	</FilesMatch>
</IfModule>
EOF

cat > "$WEB_SRC/headers.conf" <<'EOF'
# W56 — nginx deploy headers for the Stickverse web build.
# Include from a server/location block, e.g.:  include /etc/nginx/headers.conf;
# MIME types (required: browsers refuse to stream mis-typed wasm)
types {
	application/wasm        wasm;
	application/javascript  js;
	application/octet-stream pck;
}
# Single-threaded build (variant/thread_support=false): COOP/COEP optional.
# Keep them enabled — they become mandatory the moment thread support is on.
add_header Cross-Origin-Opener-Policy "same-origin" always;
add_header Cross-Origin-Embedder-Policy "require-corp" always;
# Precompressed variants (nginx: use ngx_http_gzip_static / a .br module, or
# front with a CDN that honors precompressed assets)
location ~ \.wasm\.br$ { add_header Content-Encoding "br"; add_header Content-Type "application/wasm"; }
location ~ \.js\.br$   { add_header Content-Encoding "br"; add_header Content-Type "application/javascript"; }
location ~ \.wasm\.gz$ { add_header Content-Encoding "gzip"; add_header Content-Type "application/wasm"; }
location ~ \.js\.gz$   { add_header Content-Encoding "gzip"; add_header Content-Type "application/javascript"; }
EOF
log "Wrote $WEB_SRC/.htaccess and $WEB_SRC/headers.conf"

# ------------------------------------------------------- 5. deploy checklist
echo
echo "=== Deploy checklist (NO AUTO-DEPLOY — approval gated, see AGENTS.md) ==="
cat <<'EOF'
[ ] 1. Human approval obtained before any deploy (AGENTS.md: never publish).
[ ] 2. Upload godot/builds/web/* INCLUDING the .gz/.br sidecars.
[ ] 3. Host serves .wasm as application/wasm (curl -I check).
[ ] 4. Host serves .br/.gz with matching Content-Encoding, or ignores them.
[ ] 5. COOP/COEP headers set (required only for threaded builds).
[ ] 6. GitHub Pages: COOP/COEP CANNOT be set -> single-threaded export is
       mandatory (current preset already uses variant/thread_support=false).
[ ] 7. Smoke-test in a browser: loading progress reaches 100%, canvas has
       keyboard focus after one click, no console errors.
EOF
echo
log "Done. Artifacts in $OUT_DIR; headers in $WEB_SRC."
