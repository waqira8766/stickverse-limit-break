# Mobile integration (W62)

Device-detection, orientation and render-budget layer that wires W15's touch
stack (`scripts/input/touch_source.gd`, `touch_layout.gd`,
`scripts/ui/touch_controls.gd`, `scenes/ui/touch_overlay.tscn`) onto real
phones. Everything here is **presentation only**: nothing in `scripts/mobile/`
writes sim state, and the fixed 60 Hz simulation is invariant across all
presets (asserted in `tests/mobile_test.gd`).

## Modules

| File | Class | Role |
| --- | --- | --- |
| `scripts/mobile/mobile_profile.gd` | `MobileProfile` (RefCounted) | Detects device class (android/ios/web/desktop), screen size, DPI, safe area, orientation; recommends config; persists user overrides in `user://mobile.cfg` |
| `scripts/mobile/orientation_manager.gd` | `OrientationManager` (Node) | Debounced viewport-size watcher; emits `orientation_changed(is_portrait)` |
| `scripts/mobile/render_budget.gd` | `RenderBudget` (Node) | Applies presets: render scale, MSAA, shadow atlas, fps cap |

## Device detection

`MobileProfile.detect_device_class()` maps `OS.get_name()`: `Android`→android,
`iOS`→ios, `Web`→web, anything else→desktop. android/ios/web are treated as
mobile (overlay on, low preset). `detect_safe_area()` returns
`DisplayServer.get_display_safe_area()`; when the platform cannot answer
(headless, or an empty rect) it falls back to `Rect2i()` — **zero insets** —
so desktop never fakes a cutout.

## Presets (`RenderBudget.apply_preset(level)`)

| Level | Render scale | MSAA | Shadow atlas | `Engine.max_fps` | Intended for |
| --- | --- | --- | --- | --- | --- |
| 0 (low) | 0.75 | off | 0 (off) | 60 | phones / mobile default |
| 1 (medium) | 0.85 | 2x | 4096 | 60 | stronger phones, tablets |
| 2 (high) | 1.0 | 4x | 4096 | 0 (uncapped) | desktop |

Render scale is clamped to **0.5..1.0** (`RenderBudget.clamp_render_scale`).
Shadow atlas is set via `RenderingServer.viewport_set_positional_shadow_atlas_size`
because the root `Window` rejects a direct `shadow_atlas_size` write.

## Sim-Hz invariant

Presets change only presentation: `scaling_3d_scale`, MSAA, shadow atlas and
`Engine.max_fps` (frame cap — rendering pacing, not physics). The simulation
remains `SimConst.FIXED_HZ == 60` with integer ticks before, during and after
every preset; `RenderBudget.sim_hz_preserved()` exists for tests, and
`tests/mobile_test.gd` asserts `FIXED_HZ == 60` after `apply_preset` on every
level. Never read wall-clock time in combat, AI or abilities.

## Orientation flow

1. `OrientationManager` connects to `viewport.size_changed`.
2. Rapid resizes are debounced (`DEBOUNCE_FRAMES = 8` process frames of
   stability); only settled geometry emits.
3. On change: `orientation_changed(is_portrait)` fires, then registered
   listeners (`add_listener(callable)`) relayout — connect
   `TouchControls.apply_layout` and the HUD relayout here. Portrait when
   `size.y >= size.x` (390x844 portrait, 844x390 and 1280x720 landscape).

## Orchestrator boot calls (before the fight scene)

```gdscript
var profile := MobileProfile.detect()
var cfg := profile.effective_config()          # recommendations + user://mobile.cfg overrides

var budget := RenderBudget.new()
add_child(budget)
budget.apply_preset(int(cfg["quality_preset"])) # presentation only

var orient := OrientationManager.new()
add_child(orient)
orient.add_listener(touch_controls.apply_layout)
orient.add_listener(hud.relayout)
touch_controls.visible = bool(cfg["overlay_enabled"])
touch_controls.set_layout(preload("res://scripts/input/touch_layout.gd").new(cfg))
```

## Android export settings that matter

`export_presets.cfg` (orchestrator-owned):

- **Orientation**: `screen/orientation` = sensor landscape (844x390 primary) or
  sensor portrait per the design decision; Godot handles rotation, and
  `OrientationManager` relayouts on it.
- **Immersion**: ` immersive_mode = true` (hide system bars), `hide status bar`,
  `keep screen on` during fights.
- **Display**: enable `high DPI` only with preset >= 1; preset 0 renders at 0.75
  scale and does not benefit from extra pixels.
- **Renderer**: Mobile (Forward+ not recommended on GLES-class devices).

## Tests

```bash
godot --headless --path godot -s tests/mobile_test.gd
```

Current result: **29/29 passed** (verified headless).
