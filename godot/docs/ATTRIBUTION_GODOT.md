# ATTRIBUTION — Godot 4.8 rebuild

## Legal position (fan prototype)

Stickverse: Limit Break is a **local, non-commercial fan prototype**. Its
connection to any franchise is **character names only** — no copyrighted
artwork, models, textures, music, logos, fonts (non-licensed), or dialogue
from any franchise is used or permitted. Everything shipped under `godot/`
is either:

- **generated procedurally** by scripts in `godot/tools_asset/` (original
  work of this project), or
- **permissively licensed** third-party content listed in the table below
  (accepted licenses: MIT, Apache-2.0, CC0, CC-BY, OFL; **no GPL** in
  shipped code/assets).

**This build is not licensed for commercial publication.** Before any
public commercial release, an original-name rebrand and a full asset audit
are required.

## Third-party assets

Every external asset gets exactly one row here, naming the files it covers
in `godot/assets/`. Rows are the gate enforced by
`tools_asset/import_model.sh` and `tools_asset/validate_model.gd`: an
unlisted file is rejected at intake.

| Name | Version | Author | License | URL | Files | Modifications |
| --- | --- | --- | --- | --- | --- | --- |
| Bebas Neue | — | Dharma Type (© 2010) | SIL OFL 1.1 | https://fonts.google.com/specimen/Bebas+Neue | `assets/fonts/OFL-BebasNeue.txt` (license copy; woff2 lives in browser build `assets/fonts/BebasNeue-Regular.woff2`) | None (license text copied verbatim) |
| Chakra Petch | — | The Chakra Petch Project Authors (© 2018) | SIL OFL 1.1 | https://github.com/m4rc1e/Chakra-Petch | `assets/fonts/OFL-ChakraPetch.txt` (license copy; woff2 lives in browser build `assets/fonts/ChakraPetch-*.woff2`) | None (license text copied verbatim) |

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

## Project-generated assets (no third-party rights; provenance recorded)

These are original procedural outputs of this repository. Listed here for
provenance, not licensing obligations.

| Name | Version | Author | License | URL | Files | Modifications |
| --- | --- | --- | --- | --- | --- | --- |
| Ink paper grain texture | 1 | Stickverse contributors (procedural) | Original work — fan prototype | `godot/tools_asset/gen_textures.py` / `gen_textures.gd` | `godot/assets/textures/ink_paper_grain.png` | None (generated artifact) |
| Halftone dot screen texture | 1 | Stickverse contributors (procedural) | Original work — fan prototype | `godot/tools_asset/gen_textures.py` / `gen_textures.gd` | `godot/assets/textures/halftone_dots.png` | None (generated artifact) |
| Cloud gradient texture | 1 | Stickverse contributors (procedural) | Original work — fan prototype | `godot/tools_asset/gen_textures.py` / `gen_textures.gd` | `godot/assets/textures/cloud_gradient.png` | None (generated artifact) |
| Radial glow texture | 1 | Stickverse contributors (procedural) | Original work — fan prototype | `godot/tools_asset/gen_textures.py` / `gen_textures.gd` | `godot/assets/textures/radial_glow.png` | None (generated artifact) |
| Ground crack decal texture | 1 | Stickverse contributors (procedural) | Original work — fan prototype | `godot/tools_asset/gen_textures.py` / `gen_textures.gd` | `godot/assets/textures/ground_crack.png` | None (generated artifact) |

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
