# third_party — vendored code

Rules for anything kept verbatim in this directory:

- MIT / Apache-2.0 / CC0 / CC-BY / OFL only. No GPL.
- One subdirectory per upstream project, with its `LICENSE` copied verbatim.
- Every vendored project gets a row in the attribution doc required by
  `godot/CONTRACTS.md` (`godot/docs/ATTRIBUTION_GODOT.md`, W21).
- No editor plugins that need `project.godot` changes (orchestrator-owned).
  Runtime scripts only; gizmos, icons and `plugin.cfg` stay out.
- No runtime network access, no native binaries without an approval note.

## Current state

**Empty.** Nothing is vendored yet.

Candidates from `godot/docs/REPO_EVAL.md` §A:

- **Destronoi** (MIT, George Power) — the VST fracture algorithm is being
  *ported* by W18 into `godot/scripts/physics_k/fracture_vst.gd`, not vendored as
  a plugin. Do not copy the `@tool` `DestronoiNode` wrapper here.
- **WiggleBone** (MIT, Simon Schoenenberger / Detomon) — optional runtime
  `SkeletonModifier3D` for W6/W7 hair and sash. If taken, vendor only the
  runtime scripts and `LICENSE`, never `plugin.gd` or the gizmo scripts.

Prefer porting into an owned module when the upstream is one or two small
files; reserve this directory for code we intend to keep byte-for-byte.
