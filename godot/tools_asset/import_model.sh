#!/usr/bin/env bash
# =============================================================================
# import_model.sh — glTF intake flow for the Godot 4.8 rebuild
# =============================================================================
# Documents and pre-checks the intake of any external glTF/GLB model into
# godot/assets/models/ before the Godot editor/import step (which workers do
# NOT run — see CONTRACTS.md). External models are EXCEPTIONS, not the
# default: prefer procedural geometry. Every intake needs a license row in
# godot/docs/ATTRIBUTION_GODOT.md (MIT/Apache/CC0/CC-BY/OFL only; no GPL).
#
# Mixamo is BANNED for this project (account-gated ToS, non-redistributable
# download terms). See ATTRIBUTION_GODOT.md § Prohibited sources.
#
# Usage:
#   tools_asset/import_model.sh <path/to/model.glb|gltf> [destination_dir]
#   tools_asset/import_model.sh --check <path/to/model.glb|gltf>
#
# Steps performed here (no Godot required):
#   1. Verify the file exists and is a glTF 2.0 container.
#   2. Static checks: tri/texture budgets, absent textures, node scale spikes.
#   3. Attribution row check against godot/docs/ATTRIBUTION_GODOT.md.
#   4. Print the manual editor/import + .import checklist for the lead.
# =============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ATTRIB="${REPO_ROOT}/godot/docs/ATTRIBUTION_GODOT.md"

# Budgets — keep in sync with godot/docs/ASSET_BUDGET.md and validate_model.gd.
TRI_BUDGET_FIGHTER=30000
TRI_BUDGET_STAGE=100000
TEX_MAX_EDGE=1024
MAX_TEXTURES=8

die() { echo "FAIL: $*" >&2; exit 1; }

usage() { sed -n '2,20p' "${BASH_SOURCE[0]}"; exit 2; }

[ $# -ge 2 ] || usage
MODE="$1"; SRC="$2"

[ -f "$SRC" ] || die "model not found: $SRC"
case "$(basename "$SRC")" in
  *.glb|*.gltf) ;;
  *) die "only .glb/.gltf glTF 2.0 files are accepted" ;;
esac

# --- Parse the glTF JSON (embedded for .glb, the file itself for .gltf) -----
JSON="$SRC"
if [[ "$SRC" == *.glb ]]; then
  JSON="$(mktemp /tmp/opencode/gltf-XXXXXX.json)"
  # GLB: 12-byte header, then JSON chunk (length + type at offsets 12..19).
  python3 - "$SRC" "$JSON" <<'PY'
import json, struct, sys
with open(sys.argv[1], "rb") as f:
    data = f.read()
magic, ver, total = struct.unpack_from("<III", data, 0)
assert magic == 0x46546C67, "not a GLB"
jlen, jtype = struct.unpack_from("<II", data, 12)
assert jtype == 0x4E4F534A, "bad JSON chunk"
open(sys.argv[2], "w").write(data[20:20 + jlen].decode("utf-8"))
PY
fi

# --- Static budget checks ----------------------------------------------------
python3 - "$JSON" "$SRC" "$TRI_BUDGET_FIGHTER" "$TRI_BUDGET_STAGE" "$TEX_MAX_EDGE" "$MAX_TEXTURES" <<'PY'
import json, struct, sys, os
jpath, src, tri_f, tri_s, tex_edge, max_tex = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
g = json.load(open(jpath))
fails = []

meshes = g.get("meshes", [])
tris = 0
for m in meshes:
    for p in m.get("primitives", []):
        idx = p.get("indices")
        if idx is not None:
            count = g["accessors"][idx].get("count", 0)
        else:
            pos = p.get("attributes", {}).get("POSITION")
            count = g["accessors"][pos].get("count", 0) if pos is not None else 0
        tris += count // 3
print(f"  triangles: {tris} (fighter budget {tri_f}, stage budget {tri_s})")
if tris > tri_s:
    fails.append(f"triangle count {tris} exceeds even the stage budget {tri_s}")

images = g.get("images", [])
print(f"  textures: {len(images)} (max {max_tex})")
if len(images) > max_tex:
    fails.append(f"{len(images)} textures exceeds budget {max_tex}")
for img in images:
    uri = img.get("uri")
    if uri and not uri.startswith("data:"):
        base = os.path.dirname(src)
        p = os.path.join(base, uri)
        if not os.path.exists(p):
            fails.append(f"missing texture file: {uri}")
        elif p.lower().endswith(".png"):
            with open(p, "rb") as f:
                head = f.read(24)
            w, h = struct.unpack(">II", head[16:24])
            print(f"  texture {uri}: {w}x{h} (max edge {tex_edge})")
            if max(w, h) > tex_edge:
                fails.append(f"texture {uri} is {w}x{h}, exceeds max edge {tex_edge}")
    elif not uri:
        # Buffer view-backed image (GLB) — dimensions checked at import time.
        print(f"  texture (embedded): size checked at import")

# Node scale spikes: an unadjusted export often arrives in cm or with a
# 0.01 scale on a root node. Flag non-uniform or extreme scales.
def walk(nodes):
    for n in nodes:
        s = n.get("scale", [1, 1, 1])
        if any(abs(v - 1.0) > 0.001 for v in s):
            print(f"  NOTE node '{n.get('name', '?')}' has scale {s} — verify orientation/scale per checklist step 5")
        walk(n.get("children", []))
walk(g.get("nodes", []))

if fails:
    print("\n".join("FAIL: " + f for f in fails))
    sys.exit(1)
print("  budget checks: OK")
PY

# --- Attribution row check ---------------------------------------------------
BASENAME="$(basename "$SRC")"
grep -q "$BASENAME" "$ATTRIB" || die "no attribution row mentioning '$BASENAME' in godot/docs/ATTRIBUTION_GODOT.md — add Name|Version|Author|License|URL|Files|Modifications first"
echo "  attribution row: found for $BASENAME"

# --- Manual checklist (lead runs the editor/import; workers never do) --------
if [ "$MODE" != "--check" ]; then
  DEST="${3:-${REPO_ROOT}/godot/assets/models}"
  echo
  echo "== Intake checklist for $BASENAME (lead-only editor steps) =="
  echo " 1. Destination: $DEST (copy the file + any external textures)."
  echo " 2. Godot import defaults for mobile: generate LODs OFF (hand-tuned),"
  echo "    mesh compression ON, import scale verified to meters (fighter ≈ 1.7m tall)."
  echo " 3. .import settings: 'Root Type=Node3D'; confirm -Z forward, Y up,"
  echo "    no baked rotation hiding in the root node (check in-editor gizmo)."
  echo " 4. Re-export .glb if the source ships .fbx — FBX converters are NOT trusted here."
  echo " 5. Verify scale/orientation: import into a throwaway scene, compare"
  echo "    against a 1.7m reference capsule; fix export scale, not scene scale."
  echo " 6. Textures: downscale to budget (see ASSET_BUDGET.md), force sRGB for"
  echo "    albedo/emissive, linear for normals/masks; VRAM-compress (BPTC/S3TC)."
  echo " 7. Attribution row exists (checked above) with the final file list."
  echo " 8. Record the intake in godot/docs/EVIDENCE_MANIFEST.md."
  echo
  echo "Dry run only — nothing was copied. Copy manually; do not run the Godot editor."
else
  echo "  --check passed: $BASENAME is eligible for intake (attribution + budgets)."
fi
