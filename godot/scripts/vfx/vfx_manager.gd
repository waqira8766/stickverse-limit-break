class_name VfxManager
extends Node3D
## Stickverse VFX director — presentation-only port of src/vfx/VFXManager.ts.
##
## Reads sim dictionaries, Battle.projectiles/zones and rig bones; never writes
## simulation state. Owns every pooled GPU resource and frees only on shutdown.
##
## Self-driving integration (see docs/VFX_WIRING.md):
##   var vfx := VfxManager.new()
##   add_child(vfx)                    # _ready subscribes to SvcEvents itself
##   vfx.attach(battle, views)        # optional; auto-wire finds MatchController
##   # optional explicit tick: vfx.update(delta) — otherwise auto_wire drives.
##   vfx.shutdown()
##
## `attach(battle, views)` takes the Battle object (or an equivalent Dictionary
## with fighters/projectiles/zones) and the scene view records. Views may be
## the Dictionary records FightScene builds ("node"/"skeleton"/"spec") or rig
## objects. Nothing in FightScene is read — the manager only duck-reads the
## two documented MatchController properties (`battle`, `views`).
##
## Determinism: visual variation uses Rng streams derived from the manager seed
## (Rng.derive-style forking via Rng.new with separate constants), never
## randi()/randf(). Hitstop does not pause these timers, like the TS director.

const LayersScript := preload("res://scripts/vfx/layers.gd")
const ParticlesScript := preload("res://scripts/vfx/particles.gd")
const TrailsScript := preload("res://scripts/vfx/trails.gd")
const AfterimagesScript := preload("res://scripts/vfx/afterimages.gd")
const ScreenFxScript := preload("res://scripts/vfx/screen_fx.gd")
const AURA_SHADER := preload("res://shaders/aura_flame.gdshader")

const AURA_QUAD := Vector2(1.55, 2.2)
const RIBBON_BONES := [&"hand_l", &"hand_r", &"foot_l", &"foot_r"]
const KICK_WORDS := ["kick", "tail", "heel", "sweep", "meteor", "skyfall", "gravity", "rising", "hammer", "lotus", "crescent"]
const BONE_LIST := [
	&"hips", &"spine", &"chest", &"neck", &"head",
	&"shoulder_l", &"upperarm_l", &"lowerarm_l", &"hand_l",
	&"shoulder_r", &"upperarm_r", &"lowerarm_r", &"hand_r",
	&"thigh_l", &"shin_l", &"foot_l",
	&"thigh_r", &"shin_r", &"foot_r",
]
const CRACKLE_TAGS := ["lightning", "crackle", "blueLightning", "purpleLightning", "crimsonLightning"]
const WING_TAGS := ["wings", "wingedArmor", "susanoo"]
const IGNORED_VFX := [
	"hit_spark", "counter_hit", "block_spark", "parry_flash", "counter_reflect",
	"solar_hit", "void_hit", "energy_projectile_hit", "ultimate_hit",
	"ultimate_finish", "void_finish", "cinematic_enter", "transform_burst",
]

## README budget table: spark/ink/ember active caps and afterimage slots.
const QUALITY_TABLE := {
	"low": {"scale": 0.38, "sparks": 152, "ink": 49, "embers": 38, "afterimages": 3, "aura": 0.82},
	"medium": {"scale": 0.75, "sparks": 300, "ink": 98, "embers": 75, "afterimages": 5, "aura": 1.0},
	"high": {"scale": 1.0, "sparks": 400, "ink": 130, "embers": 100, "afterimages": 9, "aura": 1.0},
	"ultra": {"scale": 1.2, "sparks": 480, "ink": 160, "embers": 140, "afterimages": 14, "aura": 1.0},
}

var create_screen_fx := true
## Self-driving mode: with no explicit update() calls, the manager ticks
## itself once per render frame from the sources handed to attach() (or, if
## none, from a sibling MatchController's `battle`/`views` properties). An
## explicit update() in the same frame suppresses the auto pass. Presentation
## only — the auto pass never touches simulation state.
var auto_wire := true
var quality_tier: StringName = &"high"

var layers = null
var particles = null
var trails = null
var afterimages = null
var screen_fx = null

var _auto_controller = null
var _auto_views_key := ""
var _auto_poll := 0
var _last_update_frame := -1
var _attached_battle: Variant = null
var _attached_views: Array = []

var _views: Array = []
var _sims: Array = []
var _battle: Dictionary = {}
var _built := false
var _disposed := false
var _unsubs: Array = []

var _seed_rng := Rng.new(0x51c71b0a)
var _rng: Rng = null
var _particle_rng: Rng = null
var _afterimage_rng: Rng = null
var _time := 0.0
var _quality_scale := 1.0
var _aura_quality := 1.0

var _aura_groups: Array = []
var _aura_materials: Array = []
var _aura_base_colors: Array = []
var _aura_base_modes: Array = []
var _wing_groups: Array = []
var _wing_materials: Array = []
var _aura_pulse: Array = [0.0, 0.0]
var _aura_ember_timer: Array = [0.0, 0.0]
var _auto_afterimage_timer: Array = [0.0, 0.0]
var _form_mote_timer: Array = [0.0, 0.0]
var _form_crackle_timer: Array = [0.0, 0.0]
var _form_keys: Array = ["", ""]
var _form_profiles: Array = [
	{"wings": false, "orbit": 0, "crackle": false, "mode": -1},
	{"wings": false, "orbit": 0, "crackle": false, "mode": -1},
]
var _skeleton_cache := {}
var _shake_dust_timer := 0.0
var _last_impact := Vector3.ZERO
var _has_last_impact := false


static func _empty_profile() -> Dictionary:
	return {"wings": false, "orbit": 0, "crackle": false, "mode": -1}


func _ready() -> void:
	ensure_setup()
	set_process(auto_wire)


func _process(delta: float) -> void:
	if not auto_wire or _disposed or not _built:
		return
	if _last_update_frame == Engine.get_process_frames():
		return  # An explicit update() already ticked this frame.
	var source := _auto_source()
	if source.is_empty():
		return
	update(delta, source["sims"], source["battle"])


## Resolves the auto-pass data source: attach() sources first, else a sibling
## MatchController (`battle` + `views`, the two documented properties; the
## legacy `visuals` alias is still honored). Handles Battle objects, plain
## Dictionaries, and Dictionary or Object view records.
func _auto_source() -> Dictionary:
	var controller: Node = null
	var battle_raw: Variant = _attached_battle
	if battle_raw == null:
		controller = _find_controller()
		if controller == null:
			return {}
		battle_raw = controller.get("battle")
		if battle_raw == null:
			return {}
	var view_list := _attached_views
	if controller != null:
		var views: Variant = controller.get("views")
		if views == null:
			views = controller.get("visuals")
		if views is Array:
			view_list = views
	# Re-bind bones only when the view list identity changes (rematch), not
	# every frame. Empty lists never re-bind.
	var key := _views_key(view_list)
	if key != _auto_views_key:
		_auto_views_key = key
		attach_fighters(view_list)
	var battle := _normalize_battle(battle_raw)
	return {"sims": _sims_from(battle), "battle": battle}


func _find_controller() -> Node:
	if _auto_controller != null and is_instance_valid(_auto_controller):
		return _auto_controller
	_auto_poll += 1
	if _auto_poll % 30 != 1:
		return null
	var tree := get_tree()
	if tree == null:
		return null
	_auto_controller = tree.root.find_child("MatchController", true, false)
	return _auto_controller


func ensure_setup() -> void:
	if _built:
		return
	_built = true
	# Presentation-only derived streams: never randi()/randf().
	_rng = _seed_rng.derive(0x5f3a)
	_particle_rng = _seed_rng.derive(0x91c7)
	_afterimage_rng = _seed_rng.derive(0xa47e)

	layers = LayersScript.new()
	layers.name = "VfxLayers"
	add_child(layers)
	layers.ensure_setup()

	particles = ParticlesScript.new()
	particles.name = "VfxParticles"
	add_child(particles)
	particles.ensure_setup()

	trails = TrailsScript.new()
	trails.name = "VfxTrails"
	add_child(trails)
	trails.ensure_setup()

	afterimages = AfterimagesScript.new()
	afterimages.name = "VfxAfterimages"
	add_child(afterimages)
	afterimages.ensure_setup()
	afterimages.set_seed(int(_afterimage_rng.next_uint()))

	_build_auras()

	if create_screen_fx:
		var fx = ScreenFxScript.new()
		fx.name = "ScreenFx"
		add_child(fx)
		fx.bind_bus(_resolve_bus())
		screen_fx = fx

	_bind_events()
	set_quality(quality_tier)


func _build_auras() -> void:
	for side in 2:
		var group := Node3D.new()
		group.name = "vfx_aura_%d" % side
		group.visible = false
		add_child(group)
		var mats: Array = []
		var bases: Array = []
		var modes: Array = []
		for plane in 2:
			var quad := QuadMesh.new()
			quad.size = AURA_QUAD
			var mesh := MeshInstance3D.new()
			mesh.name = "vfx_aura_%d_%d" % [side, plane]
			mesh.mesh = quad
			mesh.position = Vector3(0.0, 1.1, 0.0)
			if plane == 1:
				mesh.rotation.y = PI * 0.5
			var mat := ShaderMaterial.new()
			mat.shader = AURA_SHADER
			mat.render_priority = 1
			mesh.material_override = mat
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mesh.extra_cull_margin = 16.0
			group.add_child(mesh)
			mats.append(mat)
			bases.append(Color.WHITE)
			modes.append(0)
		_aura_groups.append(group)
		_aura_materials.append(mats)
		_aura_base_colors.append(bases)
		_aura_base_modes.append(modes)

		var wings := Node3D.new()
		wings.name = "vfx_wings_%d" % side
		wings.visible = false
		add_child(wings)
		var wmats: Array = []
		for w in 2:
			var quad := QuadMesh.new()
			quad.size = AURA_QUAD
			var mesh := MeshInstance3D.new()
			mesh.name = "vfx_wing_%d_%d" % [side, w]
			mesh.mesh = quad
			mesh.position = Vector3(0.0, 1.1, 0.0)
			mesh.scale = Vector3(1.05, 1.0, 1.0)
			if w == 1:
				mesh.scale = Vector3(-1.05, 1.0, 1.0)
				mesh.rotation.y = 0.32
			else:
				mesh.rotation.y = -0.32
			var mat := ShaderMaterial.new()
			mat.shader = AURA_SHADER
			mat.render_priority = 3
			mat.set_shader_parameter("mode", 3.0)
			mesh.material_override = mat
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mesh.extra_cull_margin = 16.0
			wings.add_child(mesh)
			wmats.append(mat)
		_wing_groups.append(wings)
		_wing_materials.append(wmats)


## Self-driving hand-off. `battle` may be the Battle object (RefCounted/Node
## exposing fighters/projectiles/zones) or an equivalent Dictionary; `views`
## are the scene view records (Dictionaries with "node"/"skeleton"/"spec")
## or rig objects. After this call the manager needs nothing else — auto_wire
## ticks update(delta) from _process and the bus subscription fires events.
func attach(battle: Variant, views: Array = []) -> void:
	ensure_setup()
	_attached_battle = battle
	if not views.is_empty():
		_attached_views = views.duplicate()
		attach_fighters(views)
	_auto_views_key = _views_key(_attached_views)


func attach_fighters(views: Array) -> void:
	ensure_setup()
	_views = views.duplicate()
	_skeleton_cache.clear()
	for side in 2:
		var view: Variant = null
		if side < _views.size():
			view = _views[side]
		if view != null:
			_bind_aura(side, _view_aura_color(view, side), 1 if _view_id(view) == "shiro" else 0, _view_style_scale(view))
			trails.set_color(side, _view_energy(view, side))
		else:
			_hide_aura(side)
			trails.clear_side(side)
		_form_keys[side] = ""
		_form_profiles[side] = _empty_profile()
		_clear_form(side)
		_hide_wings(side)
	afterimages.clear()


func set_quality(quality: Variant) -> void:
	ensure_setup()
	var scale := 1.0
	var tier := "high"
	if quality is float or quality is int:
		scale = float(quality)
		tier = _tier_for_scale(scale)
	elif quality is String or quality is StringName:
		tier = _normalize_tier(String(quality))
		scale = float(QUALITY_TABLE[tier]["scale"])
	elif quality is Dictionary:
		if quality.has("particle_scale"):
			scale = float(quality["particle_scale"])
			tier = _tier_for_scale(scale)
		elif quality.has("tier"):
			tier = _normalize_tier(String(quality["tier"]))
			scale = float(QUALITY_TABLE[tier]["scale"])
	_quality_scale = clampf(scale, 0.35, 1.4)
	quality_tier = StringName(tier)
	var row: Dictionary = QUALITY_TABLE[tier]
	_aura_quality = float(row["aura"])
	layers.set_quality_scale(_quality_scale)
	particles.set_quality(_quality_scale, tier)
	afterimages.set_max_slots(int(row["afterimages"]))
	afterimages.set_quality_scale(_aura_quality)
	trails.set_quality_scale(_quality_scale)
	_set_aura_quality()
	if screen_fx != null and is_instance_valid(screen_fx):
		screen_fx.set_quality(_quality_scale)


static func _tier_for_scale(scale: float) -> String:
	if scale < 0.5:
		return "low"
	if scale < 0.85:
		return "medium"
	if scale < 1.2:
		return "high"
	return "ultra"


static func _normalize_tier(tier: String) -> String:
	var t := tier.to_lower()
	return t if QUALITY_TABLE.has(t) else "high"


func _set_aura_quality() -> void:
	for mats: Array in _aura_materials:
		for mat: ShaderMaterial in mats:
			mat.set_shader_parameter("quality_scale", _aura_quality)
	for mats: Array in _wing_materials:
		for mat: ShaderMaterial in mats:
			mat.set_shader_parameter("quality_scale", _aura_quality)


func _bind_events() -> void:
	var bus: Variant = _resolve_bus()
	if bus == null or not bus.has_method("subscribe"):
		return
	_unsubs.append(bus.subscribe(&"vfx", _on_vfx))
	_unsubs.append(bus.subscribe(&"hit", _on_hit))
	_unsubs.append(bus.subscribe(&"block", _on_block))
	_unsubs.append(bus.subscribe(&"parry", _on_parry))
	_unsubs.append(bus.subscribe(&"transform", _on_transform))
	_unsubs.append(bus.subscribe(&"ultimateStart", _on_ultimate_start))
	_unsubs.append(bus.subscribe(&"ultimateEnd", _on_ultimate_end))
	_unsubs.append(bus.subscribe(&"combo", _on_combo))
	_unsubs.append(bus.subscribe(&"shake", _on_shake))
	_unsubs.append(bus.subscribe(&"impactFrame", _on_impact_frame))


func _resolve_bus() -> Node:
	if not is_inside_tree():
		return null
	var tree := get_tree()
	if tree == null:
		return null
	return tree.root.get_node_or_null(^"SvcEvents")


func _unsubscribe_all() -> void:
	for off: Callable in _unsubs:
		if off.is_valid():
			off.call()
	_unsubs.clear()


## Battle object or Dictionary -> the internal presentation dict. Object.get
## takes exactly one argument (unlike Dictionary.get), so defaults are
## applied here once for both shapes.
static func _normalize_battle(battle: Variant) -> Dictionary:
	if battle is Dictionary:
		return battle
	if battle is Object and is_instance_valid(battle):
		var object := battle as Object
		return {
			"projectiles": _obj_get(object, "projectiles", []),
			"zones": _obj_get(object, "zones", []),
			"fighters": _obj_get(object, "fighters", []),
			"cinematic": _obj_get(object, "cinematic", null),
		}
	return {}


static func _obj_get(object: Object, key: String, fallback: Variant) -> Variant:
	var value: Variant = object.get(key)
	return fallback if value == null else value


## Presentation sims are the battle fighter state dictionaries (x/y/z/state/
## meter/...), exactly what the TS director consumed.
static func _sims_from(battle: Dictionary) -> Array:
	var fighters: Variant = battle.get("fighters", [])
	return fighters if fighters is Array else []


## Stable identity for a view list so a rebuild (rematch) re-binds bones but
## an unchanged list does not. Dictionary view records key on node+skeleton
## instance ids; Object views on their own instance id.
func _views_key(views: Array) -> String:
	var parts := PackedStringArray()
	for entry in views:
		if entry is Dictionary:
			var data: Dictionary = entry
			var node: Variant = data.get("node", null)
			var skeleton: Variant = data.get("skeleton", null)
			parts.append("%d:%d" % [
				(node as Object).get_instance_id() if node is Object else 0,
				(skeleton as Object).get_instance_id() if skeleton is Object else 0])
		elif entry is Object and is_instance_valid(entry):
			parts.append("%d" % (entry as Object).get_instance_id())
	return ",".join(parts)


## Called once per render frame, never from the fixed tick. Two forms:
##   update(delta)               self-driving — resolves sources from
##                               attach()/MatchController; no per-frame call
##                               needed at all when auto_wire is on.
##   update(delta, sims, battle) explicit — wins over the auto pass this
##                               frame. `battle` may be a Dictionary or a
##                               Battle-like Object; `sims` may be left empty to
##                               derive from battle.fighters.
func update(dt: float, sim_states: Array = [], battle: Variant = null) -> void:
	ensure_setup()
	if _disposed:
		return
	var resolved: Dictionary = {}
	if battle is Dictionary:
		resolved = battle
	elif battle is Object:
		resolved = _normalize_battle(battle)
	elif not _battle.is_empty():
		resolved = _battle
	elif _attached_battle != null:
		resolved = _normalize_battle(_attached_battle)
	var sims := sim_states
	if sims.is_empty():
		sims = _sims_from(resolved)

	var step := clampf(dt, 0.0, 0.05)
	_time += step
	_sims = sims
	_battle = resolved

	for side in 2:
		var view: Variant = null
		var sim: Variant = null
		if side < _views.size():
			view = _views[side]
		if side < _sims.size():
			sim = _sims[side]
		_update_aura(side, view, sim, step)
		_update_ribbons(side, view, sim, step)
		_update_auto_afterimages(side, view, sim, step)

	afterimages.update(step, _time)
	particles.advance(step)
	layers.update(step)

	var projectiles: Array = []
	var zones: Array = []
	var pj: Variant = _battle.get("projectiles", [])
	var zn: Variant = _battle.get("zones", [])
	if pj is Array:
		projectiles = pj
	if zn is Array:
		zones = zn
	layers.sync_projectiles(projectiles, _time)
	layers.sync_zones(zones, _time)
	_last_update_frame = Engine.get_process_frames()


# --- aura ----------------------------------------------------------------

func _update_aura(side: int, view: Variant, sim: Variant, dt: float) -> void:
	if sim == null or (view != null and not _view_visible(view)):
		_hide_aura(side)
		_hide_wings(side)
		_aura_pulse[side] = maxf(0.0, float(_aura_pulse[side]) - dt * 2.0)
		return

	var form: Variant = _sim_get(sim, "form", null)
	var signature := _form_signature(form)
	if signature != String(_form_keys[side]):
		_apply_form_state(side, view, form)

	var meter := clampf(_sim_float(sim, "meter", 0.0) / 100.0, 0.0, 1.0)
	var state := _sim_string(sim, "state", "idle")
	var transformed := _sim_bool(sim, "transformed", false)
	if not transformed:
		transformed = _sim_float(sim, "form_index", -1.0) >= 0.0 or _sim_float(sim, "transform_ticks_left", 0.0) > 0.0
	var cinematic := _cinematic_attacker() == side
	var intensity := 0.08 + meter * 0.32
	if transformed:
		intensity += 0.48
	if state == "charge":
		intensity += 0.24
	if cinematic:
		intensity += 0.34
	if form != null:
		intensity += 0.18 + sin(_time * 6.4 + float(side) * 2.3) * 0.06
	intensity += float(_aura_pulse[side])
	_aura_pulse[side] = maxf(0.0, float(_aura_pulse[side]) - dt * 1.8)
	intensity = minf(1.4, intensity)
	var visible_intensity := intensity * _aura_quality if intensity > 0.09 else 0.0

	var group: Node3D = _aura_groups[side]
	group.visible = visible_intensity > 0.055
	if group.visible:
		var pos := _sim_pos(sim)
		group.position = Vector3(pos.x, pos.y - 0.02, pos.z - 0.04)
		group.rotation.y = fmod(group.rotation.y + dt * 0.08, TAU)
		for mat: ShaderMaterial in _aura_materials[side]:
			mat.set_shader_parameter("time", _time)
			mat.set_shader_parameter("intensity", minf(1.5, visible_intensity))

	var profile: Dictionary = _form_profiles[side]
	if bool(profile["wings"]):
		_update_wings(side, sim, intensity)
	else:
		_hide_wings(side)

	_aura_ember_timer[side] = float(_aura_ember_timer[side]) - dt
	if intensity > 0.24 and float(_aura_ember_timer[side]) <= 0.0:
		_aura_ember_timer[side] = 0.18 - minf(0.1, intensity * 0.08)
		var color := _form_color(form, "aura", _view_energy(view, side))
		var pos := _sim_pos(sim)
		var offset := Vector3(_rng.range(-0.38, 0.38), _rng.range(0.15, 1.9), _rng.range(-0.22, 0.22))
		particles.ember_burst(pos + offset, color, 0.35, 1.1, _particle_rng)

	if int(profile["orbit"]) > 0:
		_update_form_orbit(side, sim, form, int(profile["orbit"]), dt)
	if bool(profile["crackle"]):
		_update_form_crackle(side, sim, form, dt)


func _update_wings(side: int, sim: Variant, intensity: float) -> void:
	var wings: Node3D = _wing_groups[side]
	var visible := intensity > 0.2
	wings.visible = visible
	if not visible:
		return
	var pos := _sim_pos(sim)
	var facing := _sim_float(sim, "facing", 1.0)
	wings.position = Vector3(pos.x - facing * 0.12, pos.y - 0.02, pos.z - 0.05)
	wings.rotation.y = sin(_time * 2.3 + float(side) * 1.9) * 0.07
	wings.rotation.z = sin(_time * 3.0 + float(side) * 1.3) * 0.05
	var wing_intensity := minf(1.2, intensity * 0.8)
	for mat: ShaderMaterial in _wing_materials[side]:
		mat.set_shader_parameter("time", _time)
		mat.set_shader_parameter("intensity", wing_intensity)


func _update_form_orbit(side: int, sim: Variant, form: Variant, orbit: int, dt: float) -> void:
	var big := orbit > 1
	_form_mote_timer[side] = float(_form_mote_timer[side]) - dt
	if float(_form_mote_timer[side]) > 0.0:
		return
	_form_mote_timer[side] = (0.22 if big else 0.13) / maxf(0.3, _aura_quality)
	var color := _form_color(form, "aura", _view_energy(_views[side] if side < _views.size() else null, side))
	var angle := _time * (1.15 if big else 2.3) + float(side) * 2.4 + (2.09 if big else 0.0)
	var pos := _sim_pos(sim)
	var radius_x := 0.62 if big else 0.42
	var offset := Vector3(
		cos(angle) * radius_x,
		(0.9 if big else 1.05) + sin(angle * 1.9) * (0.42 if big else 0.22),
		sin(angle) * 0.3
	)
	particles.ember_burst(pos + offset, color, 0.45 if big else 0.3, 0.35, _particle_rng)


func _update_form_crackle(side: int, sim: Variant, form: Variant, dt: float) -> void:
	_form_crackle_timer[side] = float(_form_crackle_timer[side]) - dt
	if float(_form_crackle_timer[side]) > 0.0:
		return
	_form_crackle_timer[side] = 0.11 / maxf(0.3, _aura_quality)
	var color := _form_color(form, "aura", _view_energy(_views[side] if side < _views.size() else null, side))
	var pos := _sim_pos(sim)
	particles.spark_burst(pos + Vector3(0.0, 1.35, 0.0), color, 0.2, _rng.range(-1.0, 1.0), _particle_rng)


func _apply_form_state(side: int, view: Variant, form: Variant) -> void:
	_form_keys[side] = _form_signature(form)
	var profile: Dictionary = _form_profiles[side]
	_classify_form(_form_tags(form), profile)
	if form == null:
		_clear_form(side)
		_hide_wings(side)
		_form_mote_timer[side] = 0.0
		_form_crackle_timer[side] = 0.0
		return
	var aura := _form_color(form, "aura", _view_aura_color(view, side))
	var aura2 := _form_color(form, "aura2", aura)
	_set_form(side, aura, aura2, int(profile["mode"]))
	if bool(profile["wings"]):
		_set_wing_color(side, aura, aura2)
	else:
		_hide_wings(side)
	_aura_pulse[side] = maxf(float(_aura_pulse[side]), 0.55)


func _bind_aura(side: int, color: Color, mode: int, style_scale: float) -> void:
	var group: Node3D = _aura_groups[side]
	group.scale = Vector3.ONE * style_scale
	var wings: Node3D = _wing_groups[side]
	wings.scale = Vector3.ONE * style_scale
	for plane in 2:
		var mat: ShaderMaterial = _aura_materials[side][plane]
		mat.set_shader_parameter("color_a", color)
		mat.set_shader_parameter("color_b", color)
		mat.set_shader_parameter("mode", float(mode))
		(_aura_base_colors[side] as Array)[plane] = color
		(_aura_base_modes[side] as Array)[plane] = mode


func _set_form(side: int, color: Color, color2: Color, mode: int) -> void:
	for plane in 2:
		var mat: ShaderMaterial = _aura_materials[side][plane]
		mat.set_shader_parameter("color_a", color2 if plane == 1 else color)
		mat.set_shader_parameter("color_b", color)
		if mode >= 0:
			mat.set_shader_parameter("mode", float(mode))


func _clear_form(side: int) -> void:
	for plane in 2:
		var mat: ShaderMaterial = _aura_materials[side][plane]
		mat.set_shader_parameter("color_a", (_aura_base_colors[side] as Array)[plane])
		mat.set_shader_parameter("color_b", (_aura_base_colors[side] as Array)[plane])
		mat.set_shader_parameter("mode", float((_aura_base_modes[side] as Array)[plane]))
	_hide_wings(side)


func _set_wing_color(side: int, color: Color, color2: Color) -> void:
	for w in 2:
		var mat: ShaderMaterial = _wing_materials[side][w]
		mat.set_shader_parameter("color_a", color2 if w == 1 else color)
		mat.set_shader_parameter("color_b", color)


func _hide_aura(side: int) -> void:
	(_aura_groups[side] as Node3D).visible = false


func _hide_wings(side: int) -> void:
	(_wing_groups[side] as Node3D).visible = false


# --- ribbons / afterimages ----------------------------------------------

func _update_ribbons(side: int, view: Variant, sim: Variant, dt: float) -> void:
	if view == null or sim == null or not _view_visible(view) or not _view_has_bones(view):
		trails.clear_side(side)
		return
	var cinematic := _cinematic_attacker() == side
	var state := _sim_string(sim, "state", "idle")
	var attacking := state == "attack"
	var dashing := state == "dash"
	var active := attacking or dashing or cinematic
	var animation := _move_animation(sim).to_lower()
	var kicking := false
	for word in KICK_WORDS:
		if animation.contains(word):
			kicking = true
			break
	var strength := 0.85 if dashing else 0.55 if attacking else 0.4
	var move: Variant = _sim_get(sim, "move", null)
	var kind := ""
	if move is Dictionary:
		kind = String(move.get("kind", ""))
	if kind == "special" or kind == "ultimate":
		strength += 0.25
	if _sim_bool(sim, "transformed", false):
		strength += 0.15
	if cinematic:
		strength = maxf(strength, 0.9)

	for b in RIBBON_BONES.size():
		var is_hand := b < 2
		var emphasis := (0.4 if kicking else 1.0) if is_hand else (1.0 if kicking else 0.35)
		var pos := _bone_world(view, RIBBON_BONES[b])
		trails.push_limb(side, b, dt, active, pos, clampf(strength * emphasis, 0.0, 1.35))


func _update_auto_afterimages(side: int, view: Variant, sim: Variant, dt: float) -> void:
	if view == null or sim == null or not _view_visible(view) or not _view_has_bones(view):
		_auto_afterimage_timer[side] = 0.0
		return
	var cinematic := _cinematic_attacker() == side
	var dashing := _sim_string(sim, "state", "idle") == "dash"
	var aggressive := _sim_string(sim, "state", "idle") == "attack" and _sim_bool(sim, "transformed", false)
	if not cinematic and not dashing and not aggressive:
		_auto_afterimage_timer[side] = 0.0
		return
	_auto_afterimage_timer[side] = float(_auto_afterimage_timer[side]) - dt
	if float(_auto_afterimage_timer[side]) > 0.0:
		return
	_auto_afterimage_timer[side] = 0.1 if dashing else 0.16
	var color := _view_energy(view, side)
	afterimages.spawn_from_bones(_sample_bones(view), color, 1, _sim_float(sim, "facing", 1.0), _view_style_scale(view))


func _spawn_afterimage(side: int, count: int) -> void:
	if side < 0 or side >= _views.size():
		return
	var view: Variant = _views[side]
	if view == null or not _view_visible(view) or not _view_has_bones(view):
		return
	var sim: Variant = _sims[side] if side < _sims.size() else null
	var facing := _sim_float(sim, "facing", 1.0) if sim != null else 1.0
	afterimages.spawn_from_bones(_sample_bones(view), _view_energy(view, side),
		clampi(count, 1, 3), facing, _view_style_scale(view))


func _sample_bones(view: Variant) -> Dictionary:
	var bones := {}
	for bone: StringName in BONE_LIST:
		bones[bone] = _bone_world(view, bone)
	return bones


func _view_has_bones(view: Variant) -> bool:
	if view is Dictionary:
		var data: Dictionary = view
		return data.get("skeleton", null) is Skeleton3D
	if view is Object and is_instance_valid(view):
		var object := view as Object
		return object.has_method(&"get_bone_world") or object.has_method(&"get_bone_position") \
			or object.has_method(&"bone_world") or _skeleton_for(object) != null
	return false


func _bone_world(view: Variant, bone: StringName) -> Vector3:
	if view is Dictionary:
		var data: Dictionary = view
		var rig_skeleton: Variant = data.get("skeleton", null)
		if rig_skeleton is Skeleton3D:
			var rig_index := (rig_skeleton as Skeleton3D).find_bone(String(bone))
			if rig_index >= 0:
				return (rig_skeleton as Skeleton3D).global_transform * (rig_skeleton as Skeleton3D).get_bone_global_pose(rig_index).origin
		return Vector3.ZERO
	if view == null or not (view is Object):
		return Vector3.ZERO
	if not is_instance_valid(view):
		return Vector3.ZERO
	var object := view as Object
	if object.has_method(&"get_bone_world"):
		var value: Variant = object.call(&"get_bone_world", bone)
		if value is Vector3:
			return value
	if object.has_method(&"get_bone_position"):
		var value: Variant = object.call(&"get_bone_position", bone)
		if value is Vector3:
			return value
	if object.has_method(&"bone_world"):
		var value: Variant = object.call(&"bone_world", bone)
		if value is Vector3:
			return value
	var skeleton := _skeleton_for(object)
	if skeleton != null:
		var index := skeleton.find_bone(String(bone))
		if index >= 0:
			return skeleton.global_transform * skeleton.get_bone_global_pose(index).origin
	return Vector3.ZERO


func _skeleton_for(view: Object) -> Skeleton3D:
	if not is_instance_valid(view):
		return null
	var id := view.get_instance_id()
	if _skeleton_cache.has(id):
		var cached: Variant = _skeleton_cache[id]
		return cached if cached is Skeleton3D else null
	var skeleton: Skeleton3D = null
	var found: Variant = view.get("skeleton")
	if found is Skeleton3D:
		skeleton = found
	elif view is Node:
		skeleton = (view as Node).find_child("Skeleton3D", true, false) as Skeleton3D
	_skeleton_cache[id] = skeleton
	return skeleton


# --- event wiring --------------------------------------------------------

func _on_hit(payload: Dictionary) -> void:
	var attacker_id := String(_pget(payload, "attackerId", "attacker_id", ""))
	var side := _side_index(_pget(payload, "attackerSide", "attacker_side", "left"))
	var color := _effect_color(_energy_for_fighter(attacker_id), _energy_for_side(side))
	var damage := float(payload.get("damage", 0.0))
	var critical := bool(payload.get("critical", false))
	var power := clampf((damage / 72.0) * (1.22 if critical else 1.0), 0.3, 1.9)
	var point := _payload_point(payload)
	_last_impact = point
	_has_last_impact = true
	var impact := String(payload.get("impact", "light"))
	var heavy := impact == "heavy" or impact == "slam" or impact == "ultimate" or damage > 65.0
	var facing := float(payload.get("facing", 1.0))
	_impact_burst(point, color, power, facing, heavy, true, heavy, true)
	_aura_pulse[side] = minf(1.0, float(_aura_pulse[side]) + 0.1 + power * 0.1)
	var combo := int(payload.get("combo", 0))
	if combo >= 4 and combo % 4 == 0:
		_spawn_combo_accent(point, color, power)
	if screen_fx != null and is_instance_valid(screen_fx):
		screen_fx.pulse_impact_world(point, clampf(0.45 + power * 0.32, 0.0, 1.15), 0.16 + power * 0.07)


func _on_block(payload: Dictionary) -> void:
	var defender_id := String(_pget(payload, "defenderId", "defender_id", ""))
	var side := _side_index(_pget(payload, "attackerSide", "attacker_side", "left"))
	var color := _effect_color(_energy_for_fighter(defender_id), _energy_for_side(1 - side))
	var power := clampf(0.25 + float(payload.get("damage", 0.0)) / 180.0, 0.22, 0.7)
	var point := _payload_point(payload)
	_last_impact = point
	_has_last_impact = true
	_impact_burst(point, color, power, float(payload.get("facing", 1.0)), false, false, false, true)
	if screen_fx != null and is_instance_valid(screen_fx):
		screen_fx.pulse_impact_world(point, 0.22 + power * 0.2, 0.15)


func _on_parry(payload: Dictionary) -> void:
	var point := _payload_point(payload)
	_last_impact = point
	_has_last_impact = true
	_impact_burst(point, Color.WHITE, 1.25, float(payload.get("facing", 1.0)), false, true, false, true)
	layers.spawn_ring(point, _effect_color(_energy_for_fighter(String(_pget(payload, "defenderId", "defender_id", ""))), Color.WHITE),
		0.25, 2.1, 0.3, 0.9, 1)
	if screen_fx != null and is_instance_valid(screen_fx):
		screen_fx.pulse_impact_world(point, 1.0, 0.27)


func _on_transform(payload: Dictionary) -> void:
	var side := _side_index(_pget(payload, "side", "side", "left"))
	_aura_pulse[side] = maxf(float(_aura_pulse[side]), 1.15)
	var color := _effect_color(_energy_for_fighter(String(_pget(payload, "fighterId", "fighter_id", ""))), _energy_for_side(side))
	var point := _sim_pos(_sim_at(side)) + Vector3(0.0, 1.0, 0.0)
	_impact_burst(point, color, 1.3, 1.0, false, true, false, true)
	layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.35, 4.2, 0.6, 0.75, 0)
	_spawn_afterimage(side, 2)
	if screen_fx != null and is_instance_valid(screen_fx):
		screen_fx.show_domain_pulse(color, 0.34, 1.1)
		screen_fx.pulse_impact_world(point, 0.7, 0.3)


func _on_ultimate_start(payload: Dictionary) -> void:
	var side := _side_index(_pget(payload, "side", "side", "left"))
	_aura_pulse[side] = maxf(float(_aura_pulse[side]), 1.5)
	var color := _effect_color(_energy_for_fighter(String(_pget(payload, "fighterId", "fighter_id", ""))), _energy_for_side(side))
	var point := _sim_pos(_sim_at(side)) + Vector3(0.0, 1.1, 0.0)
	_impact_burst(point, color, 1.6, 1.0, true, true, false, true)
	layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.4, 5.2, 0.8, 0.6, 0)
	if screen_fx != null and is_instance_valid(screen_fx):
		screen_fx.set_domain(color, 0.6)


func _on_ultimate_end(_payload: Dictionary) -> void:
	if screen_fx != null and is_instance_valid(screen_fx):
		screen_fx.clear_domain()


func _on_combo(payload: Dictionary) -> void:
	var hits := int(payload.get("hits", 0))
	if hits < 4 or hits % 4 != 0:
		return
	var side := _side_index(_pget(payload, "side", "side", "left"))
	var sim := _sim_at(side)
	if sim == null:
		return
	_spawn_combo_accent(_sim_pos(sim) + Vector3(0.0, 1.15, 0.0), _energy_for_side(side), 0.8)


func _on_shake(payload: Dictionary) -> void:
	var strength := float(payload.get("strength", 0.0))
	if strength < 0.8:
		return
	_shake_dust_timer -= 0.016
	if _shake_dust_timer > 0.0:
		return
	_shake_dust_timer = 0.16
	var fighters: Variant = _battle.get("fighters", [])
	if not (fighters is Array) or (fighters as Array).size() < 2:
		return
	for sim in fighters:
		var pos := _sim_pos(sim)
		particles.ink_burst(Vector3(pos.x + _rng.range(-0.5, 0.5), 0.06, pos.z + _rng.range(-0.2, 0.2)),
			Color(0.55, 0.47, 0.4), 0.35, _particle_rng)
	if _has_last_impact and strength > 1.1:
		layers.spawn_ring(_last_impact, Color.WHITE, 0.3, 2.2, 0.24, 0.35, 1)


func _on_impact_frame(payload: Dictionary) -> void:
	if not _has_last_impact:
		return
	var strength := float(payload.get("strength", 0.5))
	layers.spawn_ring(_last_impact, Color.WHITE, 0.18, 0.9 + strength * 1.4, 0.2, 0.55 + strength * 0.3, 1)
	particles.spark_burst(_last_impact, Color.WHITE, clampf(0.35 + strength * 0.5, 0.2, 1.0), 1.0, _particle_rng)


func _on_vfx(payload: Dictionary) -> void:
	var side := _side_index(payload.get("side", "left"))
	var color := _effect_color(payload.get("color", ""), _energy_for_side(side))
	var scale := clampf(float(payload.get("scale", 1.0)), 0.2, 5.0)
	var point := Vector3(float(payload.get("x", 0.0)), float(payload.get("y", 0.0)), float(payload.get("z", 0.0)))
	var dir_x := float(payload.get("dirX", payload.get("dir_x", -1.0 if side == 1 else 1.0)))
	var power := clampf(scale, 0.3, 2.4)
	var kind := String(payload.get("kind", ""))
	if IGNORED_VFX.has(kind):
		# Owned by the typed hit/block/parry/transform events; rendering both
		# would double every exchange.
		return

	match kind:
		"jump_puff":
			particles.ink_burst(point, color, 0.3, _particle_rng)
		"jump_ring":
			layers.spawn_ring(point, color, 0.3, 1.15, 0.28, 0.45, 1)
		"dash_burst", "air_dash":
			_impact_burst(point, color, 0.55, dir_x, false, false, false, false)
			_spawn_smear(point, color, 0.55, dir_x)
		"land_dust", "ground_dust":
			particles.ink_burst(point, color, 0.45, _particle_rng)
			layers.spawn_ring(Vector3(point.x, 0.02, point.z), color, 0.25, 1.4, 0.3, 0.35, 0)
			if kind == "land_dust":
				_spawn_decal(point, color, 0.8)
		"transform_ring":
			layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.3, 3.8, 0.55, 0.7, 0)
			layers.spawn_ring(point, color, 0.2, 2.2, 0.4, 0.5, 1)
		"charge_wisp":
			particles.ember_burst(point, color, 0.3, 1.0, _particle_rng)
		"guard_break":
			_impact_burst(point, color, 1.1, dir_x, false, true, false, true)
		"ko_burst":
			_impact_burst(point, color, 1.7, dir_x, true, true, true, true)
			layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.5, 5.5, 0.7, 0.7, 0)
			_pulse_world(point, 1.1, 0.3)
		"wakeup":
			particles.ink_burst(point, color, 0.25, _particle_rng)
		"afterimage":
			_spawn_afterimage(_side_index(payload.get("side", "left")), maxi(1, int(round(scale))))
		"teleport_streak", "behind_teleport":
			layers.spawn_ring(point, color, 0.15, 1.3, 0.24, 0.7, 1)
			_impact_burst(point, color, 0.55, dir_x, false, false, false, false)
			_spawn_afterimage(_side_index(payload.get("side", "left")), 1)
		"projectile_spawn", "void_projectile_spawn":
			layers.spawn_ring(point, color, 0.12, 0.65, 0.2, 0.5, 1)
		"solar_fire":
			_impact_burst(point, color, 1.0, dir_x, false, false, false, true)
			_spawn_smear(point, color, 1.0, dir_x)
		"void_orb_spawn":
			particles.ink_burst(point, color, 0.35, _particle_rng)
			layers.spawn_ring(point, color, 0.18, 0.9, 0.28, 0.55, 1)
		"void_zone_open":
			layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.25, 2.9, 0.55, 0.5, 0)
			_spawn_decal(point, color, 1.5)
		"void_zone_burst":
			_impact_burst(point, color, 1.4, dir_x, true, true, true, true)
			layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.4, 3.8, 0.5, 0.6, 0)
			_pulse_world(point, 0.7, 0.27)
		"rift_enter", "rift_exit", "afterimage_burst":
			layers.spawn_ring(point, color, 0.15, 1.45, 0.28, 0.7, 1)
			_spawn_afterimage(_side_index(payload.get("side", "left")), 2 if kind == "afterimage_burst" else 1)
		"launch_pillar":
			layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.3, 1.9, 0.4, 0.55, 0)
			particles.ember_burst(point, color, 0.6, 2.2, _particle_rng)
		"dive_trail":
			_spawn_smear(point, color, 1.1, dir_x)
			particles.spark_burst(point, color, 0.45, dir_x, _particle_rng)
		"ground_impact":
			_impact_burst(point, color, 1.7, dir_x, true, true, true, true)
			layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.4, 5.4, 0.65, 0.7, 0)
			_pulse_world(point, 1.0, 0.3)
		"rush_aura":
			_aura_pulse[_side_index(payload.get("side", "left"))] = maxf(float(_aura_pulse[_side_index(payload.get("side", "left"))]), 0.55)
			particles.ember_burst(point, color, 0.5, 1.4, _particle_rng)
		"flurry_swing":
			_spawn_smear(point, color, 0.85, dir_x)
			particles.spark_burst(point, color, 0.3, dir_x, _particle_rng)
		"barrier_form":
			layers.spawn_ring(point, color, 0.2, 1.6, 0.45, 0.65, 1)
			layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.3, 1.4, 0.4, 0.4, 0)
		"projectile_clash":
			_impact_burst(point, Color.WHITE, 1.25, dir_x, false, true, false, true)
			layers.spawn_ring(point, Color.WHITE, 0.2, 1.8, 0.3, 0.75, 1)
		_:
			_dispatch_complex(kind, point, color, power, dir_x, _side_index(payload.get("side", "left")))


func _dispatch_complex(kind: String, point: Vector3, color: Color, power: float, dir_x: float, side: int) -> void:
	if kind.ends_with("_projectile_spawn"):
		layers.spawn_ring(point, color, 0.12, 0.65, 0.2, 0.5, 1)
		particles.ember_burst(point, color, 0.3, 1.0, _particle_rng)
		return
	if kind.ends_with("_zone_open"):
		layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.25, 2.9, 0.55, 0.5, 0)
		_spawn_decal(point, color, 1.5)
		return
	if kind.ends_with("_ground_impact"):
		_impact_burst(point, color, maxf(1.2, power), dir_x, power > 1.8, true, true, true)
		layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.4, 4.4 + power, 0.6, 0.65, 0)
		_pulse_world(point, clampf(power * 0.6, 0.0, 1.1), 0.28)
		return
	if kind.ends_with("_launch"):
		layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.3, 1.9, 0.4, 0.55, 0)
		particles.ember_burst(point, color, 0.6, 2.2, _particle_rng)
		return
	if kind.ends_with("_teleport"):
		layers.spawn_ring(point, color, 0.2, 1.7, 0.35, 0.6, 1)
		_spawn_afterimage(side, 1)
		return
	if kind.ends_with("_barrier"):
		layers.spawn_ring(point, color, 0.2, 1.6, 0.45, 0.65, 1)
		layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.3, 1.4, 0.4, 0.4, 0)
		return
	if kind.ends_with("_buff"):
		_aura_pulse[side] = maxf(float(_aura_pulse[side]), 0.5)
		particles.ember_burst(point, color, 0.5, 1.5, _particle_rng)
		return
	if kind.ends_with("_grab"):
		_impact_burst(point, color, maxf(1.0, power), dir_x, false, true, false, true)
		_spawn_smear(point, color, 1.0, dir_x)
		return
	if kind.ends_with("_rush_hit") or kind.ends_with("_barrage_hit") or kind.ends_with("_stand_hit") or kind.ends_with("_clone_hit"):
		_spawn_smear(point, color, 0.9, dir_x)
		particles.spark_burst(point, color, 0.35, dir_x, _particle_rng)
		return
	if kind == "void_threads":
		particles.ember_burst(point, color, 0.5, 1.2, _particle_rng)
		return
	if kind == "void_pull" or kind == "void_teleport" or kind == "ultimate_teleport":
		layers.spawn_ring(point, color, 0.2, 1.7, 0.35, 0.6, 1)
		_spawn_afterimage(side, 1)
		return
	if kind.contains("slash") or kind.contains("beam") or kind.contains("sun_beam"):
		_spawn_smear(point, color, maxf(1.0, power), dir_x)
		_spawn_smear(point, Color.WHITE, maxf(0.6, power * 0.7), dir_x)
		_impact_burst(point, color, power, dir_x, false, true, false, true)
		_pulse_world(point, clampf(power * 0.55, 0.0, 1.1), 0.2)
		return
	if kind.begins_with("domain_") or kind.begins_with("black_hole_"):
		layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.4, 3.2 + power * 1.5, 0.6, 0.55, 0)
		particles.ink_burst(point, color, minf(1.0, power), _particle_rng)
		_spawn_decal(point, color, 2.2)
		if kind.contains("collapse") or kind.contains("ring"):
			_impact_burst(point, color, power, dir_x, false, true, false, true)
			_pulse_world(point, 0.8, 0.28)
		return
	if kind.begins_with("void_"):
		layers.spawn_ring(point, color, 0.15, 1.2 + power * 0.7, 0.28, 0.6, 1)
		_spawn_smear(point, color, power * 0.8, dir_x)
		particles.ember_burst(point, color, 0.3, 0.8, _particle_rng)
		return
	if kind.begins_with("ultimate_"):
		if kind.contains("aura") or kind.contains("charge") or kind.contains("gather"):
			_aura_pulse[side] = maxf(float(_aura_pulse[side]), 1.0)
			particles.ember_burst(point, color, 0.9, 1.8, _particle_rng)
			particles.ink_burst(point, color, 0.4, _particle_rng)
			return
		if kind.contains("afterglow"):
			layers.spawn_ring(Vector3(point.x, 0.03, point.z), color, 0.3, 3.4, 0.8, 0.4, 0)
			particles.ink_burst(point, color, 0.4, _particle_rng)
			return
		_impact_burst(point, color, maxf(1.1, power), dir_x, false, true, false, true)
		_pulse_world(point, clampf(power * 0.5, 0.0, 1.1), 0.24)
		return
	# Unknown/modded kinds still get a readable accent rather than silence.
	if power > 1.1:
		_impact_burst(point, color, power, dir_x, false, true, false, true)
	else:
		particles.ember_burst(point, color, 0.3, 0.8, _particle_rng)


# --- effect primitives ---------------------------------------------------

func _impact_burst(point: Vector3, color: Color, power: float, dir_x: float,
		heavy: bool, smoke: bool, decal: bool, ring: bool) -> void:
	var p := clampf(power, 0.25, 2.2)
	var direction := dir_x
	if absf(direction) < 0.01:
		direction = 1.0 if _rng.chance(0.5) else -1.0
	var spark_power := clampf(0.3 + p * 0.45, 0.15, 1.0)
	particles.spark_burst(point, color, spark_power, direction, _particle_rng)
	particles.ember_burst(point, color, clampf(0.25 + p * 0.35, 0.15, 1.0), 1.0 + p, _particle_rng)

	if smoke:
		particles.ink_burst(point, color, clampf(0.3 + p * 0.35, 0.15, 1.0), _particle_rng)

	if ring:
		layers.spawn_ring(point, color, 0.18 + p * 0.13, 0.8 + 1.15 * p, 0.22 + 0.08 * p, 0.72, 1)
		if point.y < 0.95:
			layers.spawn_ring(Vector3(point.x, 0.025, point.z), color, 0.28, 1.2 + 1.15 * p, 0.3 + 0.08 * p, 0.48, 0)

	if heavy:
		layers.spawn_ring(Vector3(point.x, 0.02, point.z), color, 0.45, 1.8 + 1.6 * p, 0.42 + 0.08 * p, 0.32, 0)

	if p > 0.35:
		_spawn_smear(point, color, p, direction)
		if p > 1.15:
			_spawn_smear(point, Color.WHITE, p * 0.7, -direction)

	if decal and point.y < 0.85:
		_spawn_decal(point, color, 1.0 + p * 0.8)


func _spawn_smear(point: Vector3, color: Color, power: float, dir_x: float) -> void:
	var angle := _rng.range(-0.95, 0.55) if dir_x >= 0.0 else _rng.range(PI - 0.55, PI + 0.95)
	layers.spawn_smear(Vector3(point.x, point.y, point.z + 0.015), color,
		0.55 + power * 0.38, angle, _rng.range(0.9, 1.6), _rng.range(0.055, 0.115),
		_rng.range(0.13, 0.22), 0.55)


func _spawn_decal(point: Vector3, color: Color, power: float) -> void:
	layers.spawn_decal(point, color, 0.9 + power * 0.6, 5.5 + power * 1.5, 0.55)


func _spawn_combo_accent(point: Vector3, color: Color, power: float) -> void:
	particles.spark_burst(point, color, clampf(0.15 + power * 0.2, 0.1, 0.5), 1.0, _particle_rng)


func _pulse_world(point: Vector3, strength: float, radius: float) -> void:
	if screen_fx != null and is_instance_valid(screen_fx):
		screen_fx.pulse_impact_world(point, strength, radius)


func _cinematic_attacker() -> int:
	var cinematic: Variant = _battle.get("cinematic", null)
	if cinematic is Dictionary:
		var attacker: Variant = (cinematic as Dictionary).get("attacker", -1)
		if attacker is int or attacker is float:
			return int(attacker)
	return -1


# --- lookups / payload helpers -------------------------------------------

func _sim_at(side: int) -> Variant:
	if side >= 0 and side < _sims.size():
		return _sims[side]
	return null


func _sim_pos(sim: Variant) -> Vector3:
	if sim == null:
		return Vector3.ZERO
	return Vector3(_sim_float(sim, "x", 0.0), _sim_float(sim, "y", 0.0), _sim_float(sim, "z", 0.0))


func _sim_get(sim: Variant, key: String, fallback: Variant) -> Variant:
	if sim is Dictionary:
		return (sim as Dictionary).get(key, fallback)
	if sim is Object:
		var value: Variant = (sim as Object).get(key)
		return fallback if value == null else value
	return fallback


func _sim_float(sim: Variant, key: String, fallback: float) -> float:
	var value: Variant = _sim_get(sim, key, fallback)
	if value is float or value is int:
		return float(value)
	return fallback


func _sim_bool(sim: Variant, key: String, fallback: bool) -> bool:
	var value: Variant = _sim_get(sim, key, fallback)
	if value is bool:
		return value
	if value is int or value is float:
		return float(value) != 0.0
	return fallback


func _sim_string(sim: Variant, key: String, fallback: String) -> String:
	var value: Variant = _sim_get(sim, key, fallback)
	if value is String or value is StringName:
		return String(value)
	return fallback


func _move_animation(sim: Variant) -> String:
	var move: Variant = _sim_get(sim, "move", null)
	if move is Dictionary:
		var data: Dictionary = move
		if data.has("animation"):
			return String(data["animation"])
		if data.has("motion"):
			return String(data["motion"])
	return _sim_string(sim, "move_id", "")


func _form_signature(form: Variant) -> String:
	if form == null:
		return ""
	return str(form)


func _form_tags(form: Variant) -> Array:
	if form is Dictionary:
		var data: Dictionary = form
		for key: String in ["vfxTags", "vfx_tags", "tags"]:
			if data.has(key) and data[key] is Array:
				var tags: Array = data[key]
				return tags
	return []


func _form_color(form: Variant, key: String, fallback: Color) -> Color:
	if form is Dictionary:
		var data: Dictionary = form
		if data.has(key):
			return _as_color(data[key], fallback)
	return fallback


func _classify_form(tags: Array, profile: Dictionary) -> void:
	profile["wings"] = false
	profile["orbit"] = 0
	profile["crackle"] = false
	profile["mode"] = -1
	for tag_value in tags:
		var tag := String(tag_value)
		if CRACKLE_TAGS.has(tag):
			profile["crackle"] = true
			profile["mode"] = 2
		elif WING_TAGS.has(tag):
			profile["wings"] = true
		elif tag == "truthOrbs":
			profile["orbit"] = 2
		elif tag == "godKi" or tag == "stand" or tag == "standAura":
			if int(profile["orbit"]) == 0:
				profile["orbit"] = 1
		if (tag == "susanoo" or tag == "stand" or tag == "standAura") and int(profile["mode"]) < 0:
			profile["mode"] = 1


func _pget(payload: Dictionary, camel: String, snake: String, fallback: Variant) -> Variant:
	if payload.has(camel):
		return payload[camel]
	if payload.has(snake):
		return payload[snake]
	return fallback


func _payload_point(payload: Dictionary) -> Vector3:
	var value: Variant = payload.get("point", Vector3.ZERO)
	if value is Vector3:
		return value
	if value is Dictionary:
		var data: Dictionary = value
		return Vector3(float(data.get("x", 0.0)), float(data.get("y", 0.0)), float(data.get("z", 0.0)))
	return Vector3(float(payload.get("x", 0.0)), float(payload.get("y", 0.0)), float(payload.get("z", 0.0)))


func _side_index(value: Variant) -> int:
	if value is int or value is float:
		return 1 if int(value) == 1 else 0
	if value is String or value is StringName:
		return 1 if String(value).to_lower() == "right" else 0
	return 0


func _energy_for_side(side: int) -> Color:
	var view: Variant = _views[side] if side < _views.size() else null
	return _view_energy(view, side)


func _energy_for_fighter(id: String) -> Color:
	for side in _views.size():
		var view: Variant = _views[side]
		if _view_id(view) == id:
			return _view_energy(view, mini(side, 1))
	if id == "shiro":
		return Color("#a99cff")
	if id == "ryujin":
		return Color("#ffd34d")
	return Color.WHITE


func _view_id(view: Variant) -> String:
	if view is Dictionary:
		var data: Dictionary = view
		var direct := String(data.get("id", data.get("fighter_id", "")))
		if direct != "":
			return direct
		var spec: Variant = data.get("spec", null)
		if spec is Dictionary:
			return String((spec as Dictionary).get("id", ""))
		return ""
	if view is Object and is_instance_valid(view):
		var object := view as Object
		var value: Variant = object.get("fighter_id")
		if value == null:
			value = object.get("id")
		if value is String or value is StringName:
			return String(value)
		var definition: Variant = object.get("definition")
		if definition is Dictionary:
			return String((definition as Dictionary).get("id", ""))
	return ""


func _view_palette(view: Variant) -> Dictionary:
	if view is Dictionary:
		var data: Dictionary = view
		var direct: Variant = data.get("palette", null)
		if direct is Dictionary:
			return direct
		var spec: Variant = data.get("spec", null)
		if spec is Dictionary:
			var style: Variant = (spec as Dictionary).get("style", null)
			if style is Dictionary and (style as Dictionary).get("palette", null) is Dictionary:
				return (style as Dictionary)["palette"]
		return {}
	if view is Object and is_instance_valid(view):
		var object := view as Object
		var palette: Variant = object.get("palette")
		if palette is Dictionary:
			return palette
		var definition: Variant = object.get("definition")
		if definition is Dictionary:
			var defs: Dictionary = definition
			var style: Variant = defs.get("style", null)
			if style is Dictionary:
				var style_data: Dictionary = style
				if style_data.get("palette", null) is Dictionary:
					return style_data["palette"]
	return {}


func _view_energy(view: Variant, side: int) -> Color:
	if view is Dictionary:
		var direct: Variant = (view as Dictionary).get("energy_color", null)
		if direct is Color:
			return direct
	elif view is Object and is_instance_valid(view):
		var value: Variant = (view as Object).get("energy_color")
		if value is Color:
			return value
	var palette := _view_palette(view)
	if palette.has("energy"):
		return _as_color(palette["energy"], _energy_fallback(side))
	return _energy_fallback(side)


func _view_aura_color(view: Variant, side: int) -> Color:
	if view is Dictionary:
		var direct: Variant = (view as Dictionary).get("aura_color", null)
		if direct is Color:
			return direct
	elif view is Object and is_instance_valid(view):
		var value: Variant = (view as Object).get("aura_color")
		if value is Color:
			return value
	var palette := _view_palette(view)
	if palette.has("aura"):
		return _as_color(palette["aura"], _energy_fallback(side))
	if palette.has("energy"):
		return _as_color(palette["energy"], _energy_fallback(side))
	return _energy_fallback(side)


func _view_style_scale(view: Variant) -> float:
	if view is Dictionary:
		var direct: Variant = (view as Dictionary).get("style_scale", null)
		if direct is float or direct is int:
			return maxf(0.2, float(direct))
	elif view is Object and is_instance_valid(view):
		var value: Variant = (view as Object).get("style_scale")
		if value is float or value is int:
			return maxf(0.2, float(value))
	return 1.0


func _view_visible(view: Variant) -> bool:
	if view is Dictionary:
		var data: Dictionary = view
		var direct: Variant = data.get("visible", null)
		if direct is bool:
			return direct
		var node: Variant = data.get("node", null)
		if node is Node3D:
			return (node as Node3D).visible
		return true
	if view is Object and is_instance_valid(view):
		var value: Variant = (view as Object).get("visible")
		if value is bool:
			return value
	return true


func _energy_fallback(side: int) -> Color:
	return Color("#a99cff") if side == 1 else Color("#ffd34d")


func _as_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is String or value is StringName:
		return Color.from_string(String(value), fallback)
	return fallback


func _effect_color(value: Variant, fallback: Color) -> Color:
	var color := _as_color(value, fallback)
	var luma := color.r * 0.299 + color.g * 0.587 + color.b * 0.114
	if luma < 0.04:
		return fallback
	return color


# --- lifecycle / debug ---------------------------------------------------

func particle_count() -> int:
	if not _built:
		return 0
	return particles.particle_count() + afterimages.active_slot_count()


func clear() -> void:
	if not _built:
		return
	layers.clear()
	particles.clear()
	trails.clear_all()
	afterimages.clear()
	if screen_fx != null and is_instance_valid(screen_fx):
		screen_fx.clear()
	_has_last_impact = false
	_shake_dust_timer = 0.0


func shutdown() -> void:
	if _disposed:
		return
	_disposed = true
	_unsubscribe_all()
	_views.clear()
	_skeleton_cache.clear()
	if screen_fx != null and is_instance_valid(screen_fx):
		screen_fx.dispose()
	queue_free()


## Test/VFX-bench hook: run one synthetic heavy hit without the event bus.
func debug_hit(point: Vector3, damage := 70.0) -> void:
	_on_hit({
		"attackerId": "ryujin", "defenderId": "shiro", "damage": damage,
		"point": {"x": point.x, "y": point.y, "z": point.z},
		"critical": true, "combo": 4, "impact": "heavy",
		"attackerSide": "left", "facing": 1,
	})
