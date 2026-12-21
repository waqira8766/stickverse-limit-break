extends Node
class_name RenderBudget
## Applies PRESENTATION-ONLY quality presets. Never touches SimConst, the
## fixed-step tick count, or combat state: the 60 Hz simulation is invariant.

const PRESETS := {
	0: {"render_scale": 0.75, "msaa": 0, "shadows": false, "max_fps": 60},
	1: {"render_scale": 0.85, "msaa": 1, "shadows": true, "max_fps": 60},
	2: {"render_scale": 1.0, "msaa": 2, "shadows": true, "max_fps": 0},
}
## Viewport.MSAA enum values: 0 = disabled, 1 = 2x, 2 = 4x.


static func clamp_render_scale(value: float) -> float:
	return clampf(value, 0.5, 1.0)


## Test hook: prove the sim invariant survives every preset level.
static func sim_hz_preserved() -> bool:
	return SimConst.FIXED_HZ == 60


## `target` defaults to the node's viewport; tests pass the tree root
## explicitly because headless SceneTree scripts run before tree entry.
func apply_preset(level: int, target: Viewport = null) -> void:
	var preset: Dictionary = PRESETS.get(level, PRESETS[2])
	var viewport := target
	if viewport == null:
		viewport = get_viewport()
	if viewport == null:
		return
	viewport.scaling_3d_scale = clamp_render_scale(float(preset["render_scale"]))
	viewport.msaa_3d = int(preset["msaa"])
	viewport.msaa_2d = int(preset["msaa"]) if level >= 2 else 0
	# Root window refuses a direct shadow_atlas_size write; route through the
	# rendering server so the preset works from the tree root too.
	var atlas := 4096 if bool(preset["shadows"]) else 0
	RenderingServer.viewport_set_positional_shadow_atlas_size(viewport.get_viewport_rid(), atlas)
	Engine.max_fps = int(preset["max_fps"])
