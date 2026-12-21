# Stage Browser (Godot)

Stage select data wiring for the Godot 4.8 rebuild: six stages (the core
Celestial Torii plus the five universe themes) with the exact palette
contract W13/StageManager consumes.

## Files

| File | Role |
| --- | --- |
| `godot/data/stages.json` | 6-stage catalogue with per-theme palettes |
| `godot/scripts/ui_ext/stage_browser.gd` | `class_name StageBrowser` — loader, layout, recommendation, validation |
| `godot/docs/STAGE_BROWSER.md` | This document |

## stages.json schema

```json
{
  "id": "celestial-torii",              // StageId, mirrors StageManager.ts CORE_STAGE_ID
  "name": "Celestial Torii",            // display name
  "universe": "celestial",              // roster universe echoed by the stage
  "description": "Short flavor text",   // menus / result screens
  "palette": {                          // 7 required hex roles (#rrggbb)
    "sky_top": "...", "sky_bottom": "...", "fog": "...",
    "key": "...", "fill": "...", "rim": "...", "accent": "..."
  },
  "music": "battle" | "cinematic",
  "theme_card_color": "#rrggbb"         // card art tint
}
```

## Validation rules (StageBrowser.validate())

- stages.json must exist, parse, and be a non-empty JSON array.
- Every stage needs a non-empty `id` and no duplicate ids.
- Ids must be one of the six shipped ids or match `ArenaThemeId`
  (`dragonball | onepiece | naruto | jojo | bleach`).
- Palette colors must be 7-char `#rrggbb` hex strings that parse.

## Integration

**W10 (stage select cards)** — build the grid:

```gdscript
var stages := StageBrowser.load_stages()                  # Array[Dictionary]
var layout := StageBrowser.card_layout(stages.size(), viewport_size)
for stage in stages:
    var tint: Color = Color.html(stage["theme_card_color"])
    # ... instantiate card Control, size from layout["card_size"] ...
```

**W13 (StageManager)** — hand the raw id straight through:

```gdscript
stage_manager.set_stage(stage["id"])   # "celestial-torii" or an ArenaThemeId
```

**Per-fighter recommendation** (deterministic, no RNG):

```gdscript
var stage_id := StageBrowser.recommend_for_fighter(fighter_universe)
```

Unknown universes fall back to `celestial-torii`. To add a stage, append an
entry to `stages.json` following the schema above and re-run `validate()`.
