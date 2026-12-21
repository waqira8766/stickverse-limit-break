# Accessibility (W37)

Typed GDScript helpers for accessible UI and safe presentation effects in the
Godot 4.8 rebuild. Owned files:

- `godot/scripts/ui_ext/a11y.gd` — `A11y` settings singleton + helpers
- `godot/scripts/ui_ext/focus_router.gd` — `FocusRouter` deterministic focus nav

Neither file is an autoload: `A11y` is accessed via the static singleton
`A11y.instance()` so `project.godot` stays untouched.

## Settings (persisted to `user://accessibility.cfg`)

| Setting | Values | Effect |
| --- | --- | --- |
| `ui_scale` | 0.85 / 1.0 / 1.15 / 1.3 | Multiplies theme font sizes and root minimum size on a screen root via `apply_ui_scale(root)`. Re-run at any new scale; base values are cached so it never compounds. |
| `high_contrast` | bool | `apply_high_contrast(root)` overrides theme colours to near-white text on near-black panels, adds a 4px outline and bordered flat styleboxes — a stronger foreground/background delta for low-vision players. |
| `reduce_motion` | bool | Presentation-only kill switch for camera shake, speedlines and rapid flashes. Do not branch on the flag directly: multiply intensity by `A11y.instance().motion_scale()` which returns `0.0` when enabled, `1.0` otherwise. |

Changes emit `settings_changed`; call `save_settings()` after mutating (or use
`cycle_ui_scale()` which saves for you).

## Flash safety rule (photosensitivity)

Full-screen flashes are hard-limited to **<= 3 per second** with **opacity
capped at 0.35** (`A11y.MAX_FLASHES_PER_SECOND`, `A11y.MAX_FLASH_ALPHA`),
following ITU-R BT.1702 photosensitivity guidance. The limiter is time-based
(milliseconds), so it holds at any frame rate and is deterministic for a given
timestamp input.

Usage in screen-FX code:

```gdscript
var a11y := A11y.instance()
if a11y.flash_allowed(Time.get_ticks_msec()):
    flash.color.a = a11y.clamp_flash_alpha(0.9)  # clamped to 0.35
```

`flash_allowed(now_ms)` both checks and consumes a slot — only call it when
you will actually draw the flash on a yes.

## Integration points

| Owner | Integration |
| --- | --- |
| W17 (camera) | Multiply shake amplitude and decay by `A11y.instance().motion_scale()`. |
| W8 (screen FX) | Consult `flash_allowed(now_ms)` before every full-screen flash; cap alpha with `clamp_flash_alpha()`. Scale speedlines/afterimages by `motion_scale()`. |
| W10 / W36 (screens) | Own a `FocusRouter` per screen: call `rebuild(root)` after populating or changing children, `set_neighbour()` for irregular layouts, `restore_focus()` on re-entering a screen, and connect `focus_changed` for narration. Apply `apply_ui_scale()` + `apply_high_contrast()` on the screen root after building the tree. Use `A11y.instance().describe(node)` for announced labels; set `meta/a11y_label` on icon-only controls. |
| W15 (input) | Leave focus-chain resolution to `FocusRouter`; only map directions to `move("left"/"right"/"up"/"down")`. |

## FocusRouter notes

- Neighbours come from an explicit ordered list (LIST) or row/column math
  (GRID, `set_grid_columns(n)`), with per-node overrides winning first —
  never from Godot's geometric focus-neighbour ambiguity.
- Wrapping is on by default and configurable per router (`wrap`).
- `remember()` / `restore_focus()` keep per-screen last focus; freed or hidden
  nodes are skipped and `prune()` clears them without a rescan.
- Safe on dynamically rebuilt screens: call `rebuild(root)` whenever children
  change; it rescans focusable controls deterministically.
