# ATTRIBUTION — Godot 4.8 rebuild

## Legal position (fan prototype)

Stickverse: Limit Break is a **local, non-commercial fan prototype**. Its
connection to any franchise is **character names only** — no copyrighted
artwork, models, textures, music, logos, fonts (non-licensed), or dialogue
from any franchise is used or permitted. Everything shipped under `godot/`
is either:

- **generated procedurally** by named scripts in this repository (original
  work of this project), or
- **permissively licensed** third-party content listed below (accepted
  licenses: MIT, Apache-2.0, CC0, CC-BY, OFL; **no GPL** in shipped
  code/assets).

**This build is not licensed for commercial publication.** Before any
public commercial release, an original-name rebrand and a full asset audit
are required.

Completeness is machine-checked: `tools_asset/audit_attribution.sh`
verifies every file under `assets/` matches a pattern documented in this
file and exits nonzero on any unaccounted file. Current inventory:
**401 files** (202 content files + 199 `.import` sidecars), all accounted
for. See `docs/LICENSE_AUDIT.md` for the licence posture summary.

## Inventory (authoritative counts)

| Directory | Content files | Sidecars | Total | Provenance |
| --- | --- | --- | --- | --- |
| `assets/portraits/` | 100 PNG | 100 `.import` | 200 | Generated — `portrait_gen.gd` |
| `assets/icons/` | 64 icon PNG + 1 atlas PNG + 1 `atlas.json` | 65 `.import` | 131 | Generated — `icons_gen.gd` |
| `assets/textures/` | 5 PNG | 5 `.import` | 10 | Generated — `gen_textures.py` / `gen_textures.gd` |
| `assets/audio/sfx/` | 29 OGG | 29 `.import` | 58 | Third-party CC0 (see `docs/AUDIO_ASSETS.md`) |
| `assets/fonts/` | 2 OFL license texts | — | 2 | Third-party OFL |
| **Total** | **202** | **199** | **401** | |

`assets/audio/ambience/` exists and is intentionally empty (no ambience beds
shipped; the score is synthesized in-engine — see `docs/AUDIO_ASSETS.md`).

`.import` sidecars are Godot-generated metadata for their sibling files and
inherit that file's provenance; they are not separate assets.

## Generated assets (original work — no third-party rights)

Each category below is a deterministic, reproducible output of a committed
generator script. These are original works of this project; no third-party
rights attach to them.

### Portraits — 100 PNG (`assets/portraits/`)

- **Generator:** `scripts/render_ext/portrait_gen.gd` (`PortraitGen`,
  SceneTree script; rigs via `scripts/render/rig_builder.gd` with a
  deterministic procedural-silhouette fallback; never fails to emit a file).
- **Reproduce:**
  `xvfb-run -a godot --path godot --script res://scripts/render_ext/portrait_gen.gd -- --fighters=<ids>`
- **Output:** per fighter, 3 select-card angles (256×256) + 1 hero shot
  (512×512), transparent background — 25 fighters × 4 = 100 PNG.
- **Status:** original work, no third-party rights.

### Icons — 64 icon PNGs + atlas + frame map (`assets/icons/`)

- **Generator:** `scripts/ui_ext/icons_gen.gd` (`IconsGen`, pure `Image`
  drawing, no viewport, no external inputs).
- **Reproduce:**
  `godot --headless --path godot -s scripts/ui_ext/icons_gen.gd`
- **Output:** 32 HUD icons × 2 sizes (64/128 px) = 64 PNG, plus
  `atlas.png` (1024², 128 px cells) and `atlas.json` frame map.
- **Status:** original work, no third-party rights.

### Textures — 5 PNG (`assets/textures/`)

- **Generator:** `tools_asset/gen_textures.py` (Python/Pillow reference) and
  `tools_asset/gen_textures.gd` (Godot-native equivalent).
- **Reproduce:** `python3 godot/tools_asset/gen_textures.py` (writes
  `assets/textures/`), or `godot --headless --path godot -s tools_asset/gen_textures.gd`
- **Files:** `ink_paper_grain.png`, `halftone_dots.png`,
  `cloud_gradient.png`, `radial_glow.png`, `ground_crack.png` (all 256²,
  ~62 KB total).
- **Status:** original work, no third-party rights.

### Model intake gate

`tools_asset/import_model.sh` + `tools_asset/validate_model.gd` reject any
externally sourced model that lacks a row in this document — the same gate
`audit_attribution.sh` applies to every asset category.

## Third-party assets

Every external asset gets exactly one row here, naming the files it covers
in `godot/assets/`.

| Name | Version | Author | License | URL | Files | Modifications |
| --- | --- | --- | --- | --- | --- | --- |
| Bebas Neue | — | Dharma Type (© 2010) | SIL OFL 1.1 | https://fonts.google.com/specimen/Bebas+Neue | `assets/fonts/OFL-BebasNeue.txt` (license copy; woff2 lives in browser build `assets/fonts/BebasNeue-Regular.woff2`) | None (license text copied verbatim) |
| Chakra Petch | — | The Chakra Petch Project Authors (© 2018) | SIL OFL 1.1 | https://github.com/m4rc1e/Chakra-Petch | `assets/fonts/OFL-ChakraPetch.txt` (license copy; woff2 lives in browser build `assets/fonts/ChakraPetch-*.woff2`) | None (license text copied verbatim) |
| SFX pack (29 files) | — | Kenney (www.kenney.nl), artisticdude | CC0 1.0 | https://kenney.nl/assets/ (impact-sounds, sci-fi-sounds, interface-sounds, rpg-audio); https://opengameart.org/content/swishes-sound-pack | every `assets/audio/sfx/*.ogg` (per-file source mapping in `docs/AUDIO_ASSETS.md`) | silence-trimmed, loudness-normalized to −16 LUFS, re-encoded 44.1 kHz OGG Vorbis q5 |

Audio attribution is maintained per file in `docs/AUDIO_ASSETS.md`, which is
the row-level source of truth for `assets/audio/`; the row above covers the
set. No ambience beds are shipped. Music is **not downloaded** — it is
synthesized in-engine (original work, see `src/audio/README.md`).

### Font pipeline status

The browser build ships **woff2 only**. Godot 4.8 `FontFile` needs
**TTF/OTF**. No TTF files have been invented or fetched in this repo yet,
so the Godot build currently uses a **`SystemFont` fallback** (already
registered in `godot/scripts/ui/ui_kit.gd`: heading/display font resolves
through a system font stack). When TTFs are needed:

1. Convert locally from the licensed woff2 sources, e.g.
   `pip install fonttools brotli && fonttools ttLib.woff2 decompress -o BebasNeue-Regular.ttf BebasNeue-Regular.woff2`
   (or download the upstream TTF from the URLs above and record it here).
2. Place TTFs in `godot/assets/fonts/`, keep the OFL license texts beside
   them, and add one row per font file to this table.
3. Do **not** commit converted TTFs without the corresponding OFL row.

## File manifest (machine-readable)

`audit_attribution.sh` reads the patterns between the MANIFEST markers and
checks every file under `godot/assets/` against them (sidecar categories
are listed explicitly). It also verifies the expected counts and fails on
any unaccounted file or count drift. If you add an asset, extend the
matching pattern line here (or add a third-party row above); the audit
fails otherwise.

<!-- MANIFEST:BEGIN -->
- portraits: pattern `^portraits/[a-z0-9]+_(front34|hero|lowhero|profile)\.png$` expected 100 (generated, portrait_gen.gd)
- portraits-import: pattern `^portraits/[a-z0-9]+_(front34|hero|lowhero|profile)\.png\.import$` expected 100 (sidecar)
- icons: pattern `^icons/[a-z0-9_]+_(64|128)\.png$` expected 64 (generated, icons_gen.gd)
- icons-atlas: pattern `^icons/atlas\.(png|json)$` expected 2 (generated, icons_gen.gd)
- icons-import: pattern `^icons/.*\.png\.import$` expected 65 (sidecar)
- textures: pattern `^textures/(cloud_gradient|ground_crack|halftone_dots|ink_paper_grain|radial_glow)\.png$` expected 5 (generated, gen_textures.py/.gd)
- textures-import: pattern `^textures/.*\.png\.import$` expected 5 (sidecar)
- fonts: pattern `^fonts/OFL-[A-Za-z]+\.txt$` expected 2 (third-party OFL license copies)
- audio-sfx: pattern `^audio/sfx/[a-z_0-9]+\.ogg$` expected 29 (third-party CC0; per-file source in AUDIO_ASSETS.md)
- audio-import: pattern `^audio/sfx/.*\.ogg\.import$` expected 29 (sidecar)
<!-- MANIFEST:END -->

## Prohibited sources (documented, by design)

- **Mixamo** (and any Adobe account-gated asset service): banned. Download
  terms are account-gated and non-redistributable; ToS conflicts with our
  provenance rules. Rigging/animation needs are met by the procedural clip
  pipeline (`scripts/animation/`) instead. Do not download, convert, or
  rehost Mixamo output in any form.
- Ripped game art, fonts, audio, or logos from any commercial title.
- Any asset whose license is not one of: MIT, Apache-2.0, CC0, CC-BY, OFL.
- GPL-licensed content anywhere in shipped code or assets.
- Remote asset URLs at runtime (see AGENTS.md asset rules).
