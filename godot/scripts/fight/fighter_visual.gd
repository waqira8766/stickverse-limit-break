class_name FighterVisual
extends Node3D
## Presentation proxy for one FighterSim.
##
## Builds a readable, stylised anime-stickman silhouette from the fighter's
## palette so the combat is legible before the full rig builder lands.
## Every mesh is VISIBLE by default; visibility is only ever changed by the
## KO contract (hidden only when a ragdoll has taken over).
##
## Never mutates simulation state.

const BODY_HEIGHT := 1.78
const HIP_Y := 0.92

var palette: Dictionary = {}
var meshes: Array[MeshInstance3D] = []
## Set true by the fight controller only when a ragdoll replaced this body.
var replaced_by_ragdoll := false


func _ready() -> void:
	set_process(false)


## Build limbs from style + palette. `style` is the fighter JSON `style` block.
func build(style: Dictionary, quality: int = 1) -> void:
	palette = _resolve_palette(style)
	var bulk: float = clampf(float(style.get("bulk", 1.0)), 0.8, 1.45)
	var primary: Color = palette.get("primary", Color(0.2, 0.35, 0.85))
	var secondary: Color = palette.get("secondary", Color(0.95, 0.6, 0.16))
	var skin: Color = palette.get("skin", Color(0.95, 0.79, 0.65))
	var hair: Color = palette.get("hair", Color(0.12, 0.1, 0.09))
	var energy: Color = palette.get("energy", Color(1, 0.82, 0.36))

	# Torso: tapered capsule, outfit primary.
	_add_mesh(_capsule(0.26 * bulk, 0.62 * bulk), primary, Vector3(0, 1.22, 0), "torso")
	# Hips / belt.
	_add_mesh(_capsule(0.22 * bulk, 0.2), secondary, Vector3(0, HIP_Y, 0), "belt")
	# Head.
	_add_mesh(_sphere(0.155), skin, Vector3(0, 1.66, 0), "head")
	# Hair crown (silhouette identity).
	_add_mesh(_sphere(0.175), hair, Vector3(0, 1.70, -0.01), "hair")
	# Eyes: two small emissive dots so facing reads at a distance.
	_add_mesh(_sphere(0.028), energy, Vector3(0.055, 1.665, 0.135), "eye_r", true)
	_add_mesh(_sphere(0.028), energy, Vector3(-0.055, 1.665, 0.135), "eye_l", true)
	# Arms.
	_add_mesh(_capsule(0.062, 0.42), skin, Vector3(0.30 * bulk, 1.25, 0), "arm_r")
	_add_mesh(_capsule(0.062, 0.42), skin, Vector3(-0.30 * bulk, 1.25, 0), "arm_l")
	# Legs.
	_add_mesh(_capsule(0.085, 0.52), secondary, Vector3(0.12, 0.44, 0), "leg_r")
	_add_mesh(_capsule(0.085, 0.52), secondary, Vector3(-0.12, 0.44, 0), "leg_l")
	# Feet.
	_add_mesh(_box(Vector3(0.14, 0.09, 0.28)), hair, Vector3(0.12, 0.06, 0.03), "foot_r")
	_add_mesh(_box(Vector3(0.14, 0.09, 0.28)), hair, Vector3(-0.12, 0.06, 0.03), "foot_l")
	# Energy core: chest accent (form/aura anchor).
	_add_mesh(_sphere(0.055), energy, Vector3(0, 1.32, 0.20), "core", true)

	if quality <= 0:
		# Low preset: drop the tiny detail meshes.
		for name in ["eye_l", "eye_r", "core"]:
			var node := get_node_or_null(NodePath(name))
			if node is MeshInstance3D:
				(node as MeshInstance3D).visible = false


func _resolve_palette(style: Dictionary) -> Dictionary:
	var raw: Variant = style.get("palette", {})
	var src: Dictionary = raw if raw is Dictionary else {}
	var out: Dictionary = {}
	for key in ["primary", "secondary", "accent", "skin", "hair", "energy"]:
		out[key] = _color_from(src.get(key, ""), key)
	return out


func _color_from(value: Variant, key: String) -> Color:
	var fallbacks := {
		"primary": Color(0.2, 0.35, 0.85),
		"secondary": Color(0.95, 0.6, 0.16),
		"accent": Color(0.98, 0.81, 0.36),
		"skin": Color(0.95, 0.79, 0.65),
		"hair": Color(0.12, 0.1, 0.09),
		"energy": Color(1, 0.82, 0.36),
	}
	var fallback: Color = fallbacks.get(key, Color.WHITE)
	if not (value is String):
		return fallback
	var text: String = value
	if not text.begins_with("#"):
		return fallback
	return Color.from_string(text, fallback)


func _capsule(radius: float, height: float) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = maxf(height, radius * 2.0 + 0.01)
	return mesh


func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	return mesh


func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


func _add_mesh(mesh: Mesh, color: Color, offset: Vector3, node_name: String, emissive: bool = false) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = offset
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	if emissive:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 2.2
	instance.material_override = material
	add_child(instance)
	meshes.append(instance)
	instance.visible = true
	return instance


## Place from simulation state (call every rendered frame).
func sync_from(state: Dictionary, alpha: float = 1.0) -> void:
	var x: float = lerpf(float(state.get("prev_x", state.get("x", 0.0))), float(state.get("x", 0.0)), alpha)
	var y: float = lerpf(float(state.get("prev_y", state.get("y", 0.0))), float(state.get("y", 0.0)), alpha)
	var z: float = lerpf(float(state.get("prev_z", state.get("z", 0.0))), float(state.get("z", 0.0)), alpha)
	position = Vector3(x, y, z)
	var facing: int = int(state.get("facing", 1))
	var yaw := PI * 0.5 * float(facing)
	if str(state.get("state", "")) == "launched":
		yaw += 0.35 * float(facing)
	rotation.y = yaw


## KO contract: the body hides ONLY when a ragdoll genuinely replaced it.
func set_replaced_by_ragdoll(replaced: bool) -> void:
	replaced_by_ragdoll = replaced
	visible = not replaced


## Restore visibility (round reset / rematch). Always safe to call.
func restore_visibility() -> void:
	replaced_by_ragdoll = false
	visible = true
	for mesh in meshes:
		if is_instance_valid(mesh):
			mesh.visible = true


## Form tint: shifts body/energy colour when a transformation is active.
func apply_form_tint(form: Dictionary) -> void:
	if form.is_empty():
		return
	var appearance: Variant = form.get("appearance", {})
	var app: Dictionary = appearance if appearance is Dictionary else {}
	var accent := _color_from(app.get("hairColor", form.get("aura", "")), "accent")
	for mesh in meshes:
		if not is_instance_valid(mesh):
			continue
		var material := mesh.material_override as StandardMaterial3D
		if material == null:
			continue
		if mesh.name == "hair":
			material.albedo_color = accent
		elif mesh.name == "core" or mesh.name.begins_with("eye"):
			material.emission = accent
