extends Node3D
## Instanced bone-box silhouettes — port of src/vfx/AfterimageLayer.ts.
##
## A silhouette is 16 tapered boxes between rig bones plus a head box. All live
## silhouettes share one MultiMesh (14 slots x 17 boxes) so afterimages cost a
## single draw call. Birth/life/color live on the CPU; `update` writes only the
## per-instance fade alpha into custom data, never new nodes.

const SHADER := preload("res://shaders/afterimage.gdshader")

const SLOT_CAPACITY := 14
const HEAD_INDEX := 16
const SEGMENT_COUNT := 17

const LIMB_SEGMENTS := [
	{"a": &"hips", "b": &"spine", "w": 0.145},
	{"a": &"spine", "b": &"chest", "w": 0.155},
	{"a": &"chest", "b": &"neck", "w": 0.135},
	{"a": &"neck", "b": &"head", "w": 0.095},
	{"a": &"shoulder_l", "b": &"upperarm_l", "w": 0.085},
	{"a": &"upperarm_l", "b": &"lowerarm_l", "w": 0.065},
	{"a": &"lowerarm_l", "b": &"hand_l", "w": 0.052},
	{"a": &"shoulder_r", "b": &"upperarm_r", "w": 0.085},
	{"a": &"upperarm_r", "b": &"lowerarm_r", "w": 0.065},
	{"a": &"lowerarm_r", "b": &"hand_r", "w": 0.052},
	{"a": &"hips", "b": &"thigh_l", "w": 0.09},
	{"a": &"thigh_l", "b": &"shin_l", "w": 0.085},
	{"a": &"shin_l", "b": &"foot_l", "w": 0.07},
	{"a": &"hips", "b": &"thigh_r", "w": 0.09},
	{"a": &"thigh_r", "b": &"shin_r", "w": 0.085},
	{"a": &"shin_r", "b": &"foot_r", "w": 0.07},
]

var max_slots := SLOT_CAPACITY
var _built := false
var _quality := 1.0
var _time := 0.0
var _next_slot := 0
var _mm: MultiMesh
var _node: MultiMeshInstance3D
var _mat: ShaderMaterial
var _slots: Array = []
var _slot_alpha: Array = []
var _rng := Rng.new(0xb10c5eed)


func _ready() -> void:
	ensure_setup()


func ensure_setup() -> void:
	if _built:
		return
	_built = true
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.render_priority = 2

	var box := BoxMesh.new()
	box.size = Vector3.ONE

	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = box
	_mm.instance_count = SLOT_CAPACITY * SEGMENT_COUNT
	_mm.visible_instance_count = max_slots * SEGMENT_COUNT

	_node = MultiMeshInstance3D.new()
	_node.name = "vfx_afterimages"
	_node.multimesh = _mm
	_node.material_override = _mat
	_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_node.extra_cull_margin = 64.0
	_node.visible = false
	add_child(_node)

	for i in SLOT_CAPACITY:
		_slots.append({"active": false, "birth": -999.0, "life": 1.0, "color": Color.WHITE})
		_slot_alpha.append(0.0)
	for i in SLOT_CAPACITY * SEGMENT_COUNT:
		_mm.set_instance_custom_data(i, Color(1.0, 1.0, 1.0, 0.0))
	set_quality_scale(_quality)


func set_max_slots(value: int) -> void:
	max_slots = clampi(value, 1, SLOT_CAPACITY)
	if not _built:
		return
	_mm.visible_instance_count = max_slots * SEGMENT_COUNT
	for slot in range(max_slots, SLOT_CAPACITY):
		_slots[slot]["active"] = false
		_write_slot_alpha(slot, 0.0)


func set_quality_scale(scale: float) -> void:
	_quality = clampf(scale, 0.0, 1.5)
	if _built:
		_mat.set_shader_parameter("quality_scale", _quality)


## Presentation stream handed down by VfxManager (derived from the match seed).
func set_seed(seed_value: int) -> void:
	_rng = Rng.new(seed_value)


## Snapshot a sampled rig pose into the next circular slots. `bones` maps the
## rig bone names (snake_case contract) to world positions.
func spawn_from_bones(bones: Dictionary, color: Color, count: int, facing: float, style_scale: float) -> void:
	ensure_setup()
	if max_slots <= 0:
		return
	var copies := clampi(count, 1, 3)
	for n in copies:
		var slot := _next_slot % max_slots
		_next_slot = (_next_slot + 1) % max_slots
		var birth := _time - float(n) * 0.035
		var life := 0.26 + _rng.range(0.0, 0.1)
		_slots[slot]["active"] = true
		_slots[slot]["birth"] = birth
		_slots[slot]["life"] = life
		_slots[slot]["color"] = color
		_slot_alpha[slot] = -1.0
		var offset_x := -facing * (float(n) + 0.55) * 0.1 * style_scale
		_write_slot(slot, bones, color, offset_x, style_scale)
	_node.visible = true


func _write_slot(slot: int, bones: Dictionary, color: Color, offset_x: float, style_scale: float) -> void:
	var base := slot * SEGMENT_COUNT
	for i in LIMB_SEGMENTS.size():
		var segment: Dictionary = LIMB_SEGMENTS[i]
		var a := _bone(bones, segment["a"])
		var b := _bone(bones, segment["b"])
		var width := float(segment["w"]) * style_scale
		_mm.set_instance_transform(base + i, _segment_xform(a, b, width, offset_x))
	var head := _bone(bones, &"head")
	var head_basis := Basis.from_scale(Vector3(0.23, 0.27, 0.22) * style_scale)
	_mm.set_instance_transform(base + HEAD_INDEX, Transform3D(head_basis, head + Vector3(offset_x, 0.0, 0.0)))
	_write_slot_alpha(slot, 0.0)
	_mm.set_instance_custom_data(base + HEAD_INDEX, Color(color.r, color.g, color.b, 0.0))


func update(_dt: float, time: float) -> void:
	if not _built:
		return
	_time = time
	_mat.set_shader_parameter("quality_scale", _quality)
	var any := false
	for slot in SLOT_CAPACITY:
		var item: Dictionary = _slots[slot]
		var active := bool(item["active"]) and float(item["birth"]) + float(item["life"]) > time
		var alpha := 0.0
		if active:
			var age := (time - float(item["birth"])) / maxf(0.001, float(item["life"]))
			alpha = pow(clampf(1.0 - age, 0.0, 1.0), 1.2)
			any = true
		elif bool(item["active"]):
			item["active"] = false
		var previous := float(_slot_alpha[slot])
		if absf(alpha - previous) > 0.003:
			_write_slot_alpha(slot, alpha)
	if not any:
		_node.visible = false


func _write_slot_alpha(slot: int, alpha: float) -> void:
	_slot_alpha[slot] = alpha
	var color: Color = _slots[slot]["color"]
	var tint := Color(color.r, color.g, color.b, alpha)
	var base := slot * SEGMENT_COUNT
	for i in SEGMENT_COUNT:
		_mm.set_instance_custom_data(base + i, tint)


func _segment_xform(a: Vector3, b: Vector3, width: float, offset_x: float) -> Transform3D:
	var dir := b - a
	var length := dir.length()
	if length < 0.0001:
		return Transform3D(Basis.from_scale(Vector3(0.0, 0.0, 0.0)), a)
	var y := dir / length
	var hint := Vector3.UP
	if absf(y.dot(Vector3.UP)) > 0.99:
		hint = Vector3.FORWARD
	var x := hint.cross(y)
	if x.length_squared() < 0.000001:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y).normalized()
	var basis := Basis(x, y, z) * Basis.from_scale(Vector3(width, length, width))
	var mid := (a + b) * 0.5 + Vector3(offset_x, 0.0, 0.0)
	return Transform3D(basis, mid)


func _bone(bones: Dictionary, name: StringName) -> Vector3:
	var value: Variant = bones.get(name, Vector3.ZERO)
	if value is Vector3:
		return value
	return Vector3.ZERO


func active_slot_count() -> int:
	var count := 0
	for item: Dictionary in _slots:
		if bool(item["active"]):
			count += 1
	return count


func clear() -> void:
	if not _built:
		return
	for slot in SLOT_CAPACITY:
		_slots[slot]["active"] = false
		_write_slot_alpha(slot, 0.0)
	_node.visible = false
