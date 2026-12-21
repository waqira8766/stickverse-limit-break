# ICONS — procedural HUD icon set (W42)

All icons are **generated**, not hand-drawn assets. Single source of truth:
`scripts/ui_ext/icons_gen.gd` (class `IconsGen`, a headless SceneTree script
using a pure-GDScript rasterizer over `Image` — no viewport, no GPU, fully
reproducible).

Regenerate everything (PNGs, atlas, JSON):

```bash
godot --headless --path godot -s scripts/ui_ext/icons_gen.gd
```

## Style contract

- Palette: gold `#ffcf5c` (primary), ember `#e8541e` (accent), ink `#0d0c14` (2 px-class outline).
- Transparent background, ~12 % margin, consistent stroke weight (size/13, min 4 px)
  and outline (size/32 → 2 px @64, 4 px @128).
- Shapes must stay readable at 32 px: bold fills, minimal detail, no thin hairlines.

## Icon list

| Name | Meaning | Used for |
| --- | --- | --- |
| `light` | Fast short sword | Light attack button/feedback |
| `heavy` | Axe | Heavy attack |
| `special1` | Lightning bolt | Special 1 |
| `special2` | Flame | Special 2 |
| `special3` | Four-point spark | Special 3 |
| `special4` | Three-projectile fan | Special 4 |
| `ultimate` | Sunburst | Ultimate meter/button |
| `transform` | Cycle arrows | Form/mode change |
| `block` | Shield + chevron | Block/guard |
| `dash` | Triple speed chevrons | Dash |
| `jump` | Up chevron + ground line | Jump |
| `charge` | Core + ring + top energy fan | Charge/gather |
| `pause` | Two bars | Pause |
| `mastery_star` | Five-point star | Mastery level |
| `xp_bar` | Meter bar with ember fill | XP progress |
| `currency` | Coin with diamond face | Currency count |
| `unlock_lock` | Padlock | Locked content |
| `form_orb` | Orb with orbit ring | Form indicator |
| `upgrade_chevron_up` | Double chevron up | Upgrades |
| `challenge_scroll` | Scroll with text lines | Challenges |
| `trophy` | Cup with handles | Achievements/results |
| `arrow_left/right/up/down` | Bold chevrons | Navigation |
| `confirm` | Check mark | Confirm prompts |
| `back` | Full left arrow with shaft | Back (distinct from chevrons) |
| `settings_gear` | Gear, 8 teeth, dark hole | Settings |
| `fullscreen` | Four corner brackets | Fullscreen toggle |
| `touch_toggle` | Pill with knob | Touch controls toggle |
| `sound_on` / `sound_off` | Speaker ± waves / X | Audio toggle |

## Files

Flat directory `godot/assets/icons/`, snake_case, per-size files:

- `<name>_64.png` — 64×64 (HUD default)
- `<name>_128.png` — 128×128 (menus/retina)

32 icons × 2 sizes = **64 PNGs**, plus:

- `atlas.png` — 1024×1024 RGBA, 8×4 grid of all 32 icons at 128 px, sorted alphabetically.
- `atlas.json` — frame map:

```json
{
  "image": "atlas.png",
  "size": [1024, 1024],
  "cell": 128,
  "columns": 8,
  "icons": { "light": { "x": 256, "y": 128, "w": 128, "h": 128 }, ... }
}
```

Use the atlas when drawing many icons per frame (one texture bind); use single
PNGs for simple buttons. Load once and cache — do not re-`load()` per frame.

## Loading snippet (W10 ui/ and W11 hud/)

`IconsGen.load_icon()` never fails hard: a missing texture falls back to a
dark-bordered ember square and logs a warning.

```gdscript
# Single icon (cached per node that owns it)
var icon_tex: Texture2D = IconsGen.load_icon("light")        # 64 px
var big_tex: Texture2D = IconsGen.load_icon("ultimate", 128) # 128 px

# Atlas region, if you prefer one texture for many icons
static func icon_region(icon_name: String) -> Rect2:
	var data: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://assets/icons/atlas.json"))
	var f: Dictionary = data["icons"][icon_name]
	return Rect2(f["x"], f["y"], f["w"], f["h"])

# AtlasTexture variant
var at := AtlasTexture.new()
at.atlas = load("res://assets/icons/atlas.png")
at.region = icon_region("light")
```

To add or change an icon: edit its `_ic_*` function in `icons_gen.gd`,
register it in `_register()`, re-run the script, and update the table above.
