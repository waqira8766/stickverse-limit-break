# ASSET_BUDGET — Godot 4.8 rebuild

Mobile-first budgets, mirroring AGENTS.md rendering rules. Enforced by
`godot/tools_asset/validate_model.gd` (models) and reviewed at milestone QA
(draw calls, particles). Keep numbers in sync with
`tools_asset/import_model.sh` and `validate_model.gd`.

## Frame / performance targets (low preset, mobile)

| Metric | Target |
| --- | --- |
| Frame rate | 60 fps at low preset (fixed 60 Hz sim is separate) |
| Draw calls | **≤ 120** total visible per frame |
| Particles | **≤ 550 alive** at ultra preset (scale down by preset: ultra 550 / high 350 / medium 200 / low 120) |
| Runtime network requests | 0 (no remote asset URLs) |

## Texture budgets

| Use | Max size | Format notes |
| --- | --- | --- |
| Theme / UI / decals / VFX sprites | **≤ 256 × 256 px** | PNG, 8-bit; RGBA only where transparency is needed |
| Fighter body textures (if any external) | ≤ 1024 × 1024 px, max 4 per fighter | VRAM-compress at import (BPTC/S3TC) |
| Stage textures | ≤ 1024 × 1024 px, max 8 per stage | VRAM-compress; atlases preferred |
| Fonts | TTF/OTF only; woff2 must be converted (see ATTRIBUTION_GODOT.md) | SystemFont fallback until then |

Current theme textures (all 256², procedural): `ink_paper_grain.png`,
`halftone_dots.png`, `cloud_gradient.png`, `radial_glow.png`,
`ground_crack.png` — 62 KB total, zero downloads.

## Mesh budgets

| Use | Triangles | Textures |
| --- | --- | --- |
| Fighter (staged + rigged) | **≤ 30,000** | ≤ 4 |
| Stage / arena | **≤ 100,000** | ≤ 8 |
| Prop / debris piece | ≤ 2,000 | shared atlas preferred |
| Projectile / VFX mesh | ≤ 1,000 | — |

Validator defaults match the fighter/stage rows; a model over the fighter
budget but under the stage budget is flagged for stage/prop intake only.

## Draw-call accounting (how to stay ≤ 120)

- 2 fighters: ~12 draws each (body parts + outline pass) = 24
- Arena static: ≤ 25 (batched static colliders/decor)
- VFX pool: ≤ 40 (pooled particles, trails, shockwaves)
- Debris: ≤ 15 (pooled, shared material)
- UI/HUD: ≤ 10 (CanvasLayers; theme textures are 256² so no atlasing pressure)
- Sky/cloud sea: ≤ 6 (gradient + wisp layers)

Headroom: ~10 draws for ultimates/cinematics. If a feature would exceed the
budget, cut effects before cutting gameplay legibility.

## Particle budget notes

- Pool everything (`scripts/vfx/` pattern from the browser build).
- Hitstop must not pause VFX presentation (sim rule), so budget the *alive*
  count, not the emission rate.
- Ultimate cinematics may borrow headroom from debris/UI pools, never from
  the fighter body budget.

## Intake checklist (per external asset)

1. License must be MIT/Apache/CC0/CC-BY/OFL → row in ATTRIBUTION_GODOT.md
   **before** the file lands in `godot/assets/`.
2. `tools_asset/import_model.sh --check <file>` must pass (budgets + row).
3. Scale/orientation verified against a 1.7 m reference (fighters), Y up,
   -Z forward; fix in export, not in scene nodes.
4. Textures downscaled to the rows above; sRGB vs linear set correctly.
5. Mixamo is banned; procedural rigging/animation only.
